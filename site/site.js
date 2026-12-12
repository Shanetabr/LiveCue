// Layered signal curves drawn once per size, without a continuous animation loop.
const wave = document.querySelector('canvas')
function drawWave() {
  const w = wave.clientWidth, h = wave.clientHeight
  const scale = Math.min(devicePixelRatio, 2)
  wave.width = w * scale
  wave.height = h * scale
  const ctx = wave.getContext('2d')
  ctx.scale(scale * w / 1500, scale * h / 740)
  ctx.globalCompositeOperation = 'lighter'
  for (const side of [0,1]) {
    ctx.save()
    if (side) {ctx.translate(1500, 0); ctx.scale(-1, 1)}
    const fade = ctx.createLinearGradient(0,0,640,0)
    fade.addColorStop(0,side?'#8fbeff':'#70f9bc')
    fade.addColorStop(.43,side?'#639edf':'#51d99f')
    fade.addColorStop(.8,'#31999231')
    fade.addColorStop(1,'#17879000')
    ctx.strokeStyle = fade
    for (let n=0; n<94; n++) {
      const f=n/94
      ctx.beginPath()
      ctx.moveTo(-30,(side?390:250)+f*210)
      ctx.bezierCurveTo(170, (side?30:690)-f*(side?-440:310), 295, (side?690:65)+f*240, 680, 542+f*170)
      ctx.lineWidth=n%4===0?1.5:.8
      ctx.globalAlpha=(w < 800 ? .28 : (side ? 1.8 : 1))*(.09+.38*Math.pow(1-f,3))
      ctx.stroke()
    }
    ctx.restore()
  }
}
new ResizeObserver(drawWave).observe(wave)
const dialog=document.querySelector('dialog')
const video=dialog.querySelector('video')
document.querySelector('.watch').onclick=e=>{
  if (!dialog.showModal) return
  e.preventDefault()
  dialog.showModal()
  video.play().catch(()=>{})
}
dialog.onclick=e=>{if(e.target!==video)dialog.close()}
dialog.onclose=()=>video.pause()
const shot=document.querySelector('#shot')
const choices=document.querySelectorAll('.choices button')
choices.forEach(btn=>btn.onclick=()=>{
  choices.forEach(other=>other.setAttribute('aria-pressed',String(other===btn)))
  shot.alt=btn.dataset.alt
  shot.parentNode.href=shot.src='media/'+btn.dataset.src+'.png'
})

// Only link out to a public hosted payment page. Never collect payment details here.
const supportURL = ''
if (supportURL.startsWith('https://')) {
  const payment = document.querySelector('#payment')
  payment.href = supportURL
  payment.hidden = false
  document.querySelector('#instructions').textContent =
    'Choose any amount on the payment page, select a one-time gift and confirm your payment there.'
}
