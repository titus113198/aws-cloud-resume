// Exercise the proposed client and CloudFront Function together, entirely offline.
const assert = require('node:assert/strict')
const test = require('node:test')
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')

const read = file => fs.readFileSync(path.resolve(__dirname, '..', file), 'utf8')
const client = read('Resume_Project/counter.js')
const guard = vm.runInNewContext(read('infra/counter-guard.js') + '\nhandler')
const domain = 'resume.greeneteck.com'
const origin = 'https://' + domain

async function execute(reply, pageOrigin = origin) {
  const requests = []
  const total = {textContent: '—'}
  const fetch = async (uri, options) => {
    const headers = {host: {value: domain}, origin: {value: pageOrigin}}
    for (const [key,value] of Object.entries(options.headers)) headers[key] = {value}
    const request = {uri, method: options.method, headers, querystring: {}}
    requests.push(request)
    assert.equal(options.credentials, 'omit')
    assert.equal(options.mode, 'same-origin')
    assert.equal(options.cache, 'no-store')
    assert.equal(options.body, undefined)
    return reply(options)
  }
  await vm.runInNewContext(client, {
    document: {getElementById: () => total}, location: {origin: pageOrigin},
    AbortController, fetch, setTimeout: fn => setImmediate(fn), clearTimeout: clearImmediate
  })
  return {requests, text: total.textContent}
}

const success = () => ({ok: true, json: async () => ({views: 1234})})

test('a same-origin page view passes the edge check once', async () => {
  const {requests, text} = await execute(success)
  assert.equal(text, '1,234')
  assert.equal(requests.length, 1)
  assert.equal(guard({request:requests[0]}), requests[0])
})

test('a local page never contacts the counter', async () => {
  assert.equal((await execute(success, 'http://127.0.0.1:8347')).requests.length, 0)
})

test('managed origin policy gets no viewer credentials or arbitrary headers', async () => {
  const {requests:[request]} = await execute(success)
  request.cookies = {session: {value: 'test-only'}}
  const required = {...request.headers}
  for (const name of ['cdn-loop','content-length','transfer-encoding','via']) {
    required[name] = {value: name === 'content-length' ? '0' : 'test'}
  }
  request.headers = {...required, authorization:{value:'test'}, 'x-extra':{value:'test'}}
  const forwarded = guard({request})
  assert.deepEqual(Object.keys(forwarded.cookies), [])
  assert.deepEqual(forwarded.headers, required)
})

test('edge rejects invalid methods, origins, hosts, payloads and parameters', async () => {
  const {requests:[request]} = await execute(success)
  const headers = request.headers
  for (const [change, status] of [
    [{method:'GET'},405], [{method:'OPTIONS'},405], [{uri:'/other'},403],
    [{headers:{}},403], [{headers:{...headers,origin:{value:'https://example.org'}}},403],
    [{headers:{...headers,host:{value:'example.org'}}},403],
    [{headers:{...headers,'content-length':{value:'2'}}},400],
    [{headers:{...headers,'x-amz-content-sha256':undefined}},400],
    [{querystring:{x:{value:'1'}}},400]
  ]) assert.equal(guard({request:{...request,...change}}).statusCode,status)
})

test('throttles, malformed totals, network errors and timeouts never trigger a retry', async () => {
  for (const reply of [
    () => ({ok:false,status:403}), () => ({ok:false,status:429}), () => ({ok:false,status:503}),
    () => ({ok:true,json:async()=>({views:'invalid'})}),
    () => Promise.reject(new Error('offline')),
    ({signal}) => new Promise((resolve,reject) => signal.addEventListener('abort',reject))
  ]) {
    const {requests,text} = await execute(reply)
    assert.equal(requests.length,1)
    assert.equal(text,'Unavailable')
  }
})
