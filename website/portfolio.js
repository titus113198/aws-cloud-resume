const stages = [
  ['Route 53', 'DNS lookup', 'Find my domain',
    'When you open resume.greeneteck.com, Route 53 tells your browser where to find my CloudFront distribution.',
    'logos/aws/Arch_Amazon-Route-53_48.svg'],
  ['CloudFront', 'HTTPS delivery', 'Deliver the page',
    'Your browser connects to CloudFront over HTTPS. If the requested file is already cached nearby, CloudFront returns it immediately and skips S3.',
    'logos/aws/Arch_Amazon-CloudFront_48.svg'],
  ['S3', 'Site files', 'Fetch files on a cache miss',
    'I keep the HTML, CSS, JavaScript and images in a private bucket. CloudFront fetches any missing files from S3 and sends them to your browser.',
    'logos/aws/Arch_Amazon-Simple-Storage-Service_48.svg'],
  ['JavaScript', 'Page script', 'Request the view count',
    'The visitor counter sends a POST to /api/views on this site. CloudFront signs the request before forwarding it to Lambda.',
    'logos/page-script.svg'],
  ['Lambda', 'Python handler', 'Add one page view',
    'The updated Python handler asks DynamoDB to add one in a single operation. Two visitors arriving together can both be counted without overwriting each other.',
    'logos/aws/Arch_AWS-Lambda_48.svg'],
  ['DynamoDB', 'View total', 'Display the new total',
    'DynamoDB returns the updated total to Lambda. CloudFront passes it back without caching it, and JavaScript displays the number beside the eye icon.',
    'logos/aws/Arch_Amazon-DynamoDB_48.svg']
]
const rows = document.querySelectorAll('.path')
const trace = document.querySelector('#trace')
let timer
function stop() {
  clearInterval(timer)
  timer = null
  trace.textContent = '▶ Trace a visit'
}
function show(index) {
  const [name,,heading,body] = stages[index]
  nodes.forEach((node,i) => {
    node.setAttribute('aria-pressed', i === index)
    node.classList.toggle('past', i < index)
  })
  document.querySelector('.explain h4').textContent = name + ' · ' + heading
  document.querySelector('.explain p').textContent = body
}
const nodes = stages.map(([name,label,,,icon], index) => {
  const node = document.createElement('button')
  node.innerHTML = '<img alt="" width="48" height="48" decoding="async" loading="lazy" src="' + new URL(icon, document.currentScript.src).href + '">' + name + '<span>' + label + '</span>'
  node.onclick = () => { stop(); show(index) }
  rows[index < 3 ? 0 : 1].append(node)
  return node
})
trace.onclick = () => {
  if (timer) return stop()
  let step = 0
  show(step)
  trace.textContent = '■ Stop trace'
  timer = setInterval(() => {
    show(++step)
    if (step === stages.length - 1) stop()
  }, 5000)
}
document.querySelector('.meter').onclick = () => { stop(); show(3) }
show(0)
