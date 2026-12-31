const page = document.documentElement
const url = new URL(location.href)
const preferred = url.searchParams.get('lang') || navigator.language
page.lang = preferred.startsWith('zh') ? 'zh' : 'en'

const strip = document.querySelector('#strip')
const panel = document.querySelector('#panel')
const themeButton = document.querySelector('#theme')
const sections = document.querySelectorAll('[data-panel]')
const feedback = document.querySelector('#status')
let theme = matchMedia('(prefers-color-scheme: light)').matches ? 'light' : 'dark'

function updatePreview() {
  const prefix = page.lang === 'zh' ? '' : 'en-'
  const current = document.querySelector('[aria-pressed="true"]')
  strip.src = prefix + 'strip-' + theme + '.png'
  panel.src = prefix + current.dataset.panel + '-' + theme + '.png'
  panel.alt = current.innerText
  themeButton.querySelector('[lang="zh"]').textContent = theme === 'dark' ? '浅色模式' : '深色模式'
  themeButton.querySelector('[lang="en"]').textContent = theme === 'dark' ? 'Light mode' : 'Dark mode'
}

for (const button of sections) {
  button.addEventListener('click', () => {
    for (const tab of sections) tab.setAttribute('aria-pressed', String(tab === button))
    updatePreview()
  })
}

themeButton.addEventListener('click', () => {
  theme = theme === 'dark' ? 'light' : 'dark'
  updatePreview()
})

document.querySelector('#language').addEventListener('click', () => {
  page.lang = page.lang === 'zh' ? 'en' : 'zh'
  const link = new URL(location.href)
  link.searchParams.set('lang', page.lang)
  history.replaceState(null, '', link)
  feedback.textContent = ''
  updatePreview()
})

document.querySelector('#copy').addEventListener('click', async () => {
  const command = document.querySelector('#cmd')
  try {
    await navigator.clipboard.writeText(command.textContent)
    feedback.textContent = page.lang === 'zh' ? '已复制安装命令' : 'Command copied'
  } catch {
    const range = document.createRange()
    range.selectNodeContents(command)
    const selection = getSelection()
    selection.removeAllRanges()
    selection.addRange(range)
    feedback.textContent = page.lang === 'zh' ? '已选中命令，请手动复制' : 'Command selected. Copy it manually.'
  }
})

updatePreview()
