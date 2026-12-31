// CloudFront viewer request. This filters browser traffic before Lambda.
// Origin checks complement rate limiting. They do not authenticate a visitor.
function handler(event) {
  var r = event.request
  var h = r.headers
  var domain = 'resume.greeneteck.com'
  var emptyPayload = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'
  if (r.method !== 'POST') return {statusCode: 405, headers: {allow: {value: 'POST'}}}
  if (r.uri !== '/api/views' || !h.host || h.host.value !== domain ||
      !h.origin || h.origin.multiValue || h.origin.value !== 'https://' + domain) {
    return {statusCode: 403}
  }
  var hash = h['x-amz-content-sha256']
  var size = h['content-length']
  if (Object.keys(r.querystring).length || !hash || hash.multiValue ||
      hash.value !== emptyPayload || (size && size.value !== '0')) {
    return {statusCode: 400}
  }
  // AllViewerExceptHostHeader otherwise forwards cookies and arbitrary viewer
  // headers. Keep the two application headers and CloudFront's read-only set.
  r.cookies = {}
  var allowed = ['origin', 'x-amz-content-sha256', 'cdn-loop', 'content-length',
                 'host', 'transfer-encoding', 'via']
  Object.keys(h).forEach(function (key) {
    if (allowed.indexOf(key) === -1) delete h[key]
  })
  return r
}
