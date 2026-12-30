// Test website. No import from CUP, assignment values or the acceptance oracle.
const sections = [
  ['个人与教育', '下一页', [
    ['姓名', 'text'], ['邮箱', 'email'], ['电话', 'tel'], ['学校', 'text'],
    ['学历', ['本科', '硕士', '博士']], ['毕业日期', 'text'],
  ]],
  ['意向与项目', '检查填写结果', [
    ['期望城市', ['杭州', '上海']], ['区县', []], ['岗位', 'text'],
    ['项目名', 'text'], ['项目描述', 'textarea'], ['到岗日期', 'text'],
  ]],
]

function node(tag, text, className) {
  const el = document.createElement(tag)
  if (text) el.textContent = text
  if (className) el.className = className
  return el
}

function options(select, choices) {
  select.replaceChildren(new Option('请选择', ''), ...choices.map(c => new Option(c, c)))
}

export function mountForm(root, { alternative, dynamic = true, lag = 24, onSubmit = () => {} } = {}) {
  const form = node('form')
  form.autocomplete = 'off'
  form.noValidate = true
  form.addEventListener('submit', e => { e.preventDefault(); onSubmit() })
  form.addEventListener('keydown', e => {
    if (e.key === 'Enter' && e.target.tagName !== 'TEXTAREA') {
      e.preventDefault()
      onSubmit()
    }
  })
  root.replaceChildren(form)
  const rows = []
  const pages = []
  let load = 0
  let city, district
  for (const [index, [name, next, fields]] of sections.entries()) {
    const page = node('fieldset')
    pages.push(page)
    page.hidden = index !== 0
    page.append(node('legend', name))
    const group = node('div', null, 'fields' + (alternative ? ' reverse' : ''))
    page.append(group)
    const arrange = alternative?.[index] ?? fields.map(([label], i) => [i, label])
    for (const [i, label] of arrange) {
      const [canonical, type] = fields[i]
      const input = node(Array.isArray(type) ? 'select' : type === 'textarea' ? 'textarea' : 'input')
      if (input.tagName === 'INPUT') input.type = type
      if (input.tagName === 'SELECT') options(input, type)
      if (canonical === '期望城市') city = input
      if (canonical === '区县') district = input
      const box = node('div', null, type === 'textarea' ? 'wide' : '')
      const caption = node('label', label)
      input.id = 'f-' + crypto.randomUUID()
      caption.htmlFor = input.id
      box.append(caption, input)
      group.append(box)
      rows.push({ label, input })
    }
    const button = node('button', next, 'nav')
    button.type = 'button'
    button.addEventListener('click', () => {
      if (index === 1) {
        const list = node('dl')
        for (const { label, input } of rows) list.append(node('dt', label), node('dd', input.value))
        summary.replaceChildren(list)
      }
      page.hidden = true
      pages[index + 1].hidden = false
    })
    page.append(button)
    form.append(page)
  }
  const preview = node('fieldset')
  pages.push(preview)
  preview.hidden = true
  const summary = node('div', null, 'preview')
  const submit = node('button', '提交申请', 'submit')
  submit.type = 'submit'
  preview.append(node('legend', '核对申请'), summary, submit)
  form.append(preview)
  if (dynamic) {
    district.disabled = true
    city.addEventListener('change', () => {
      const request = ++load
      options(district, [])
      district.disabled = true
      setTimeout(() => {
        if (request !== load || !form.isConnected) return
        options(district, city.value === '杭州' ? ['拱墅区', '西湖区'] : ['徐汇区', '浦东新区'])
        district.disabled = false
      }, lag)
    })
  } else options(district, ['拱墅区', '西湖区', '徐汇区', '浦东新区'])
  return form
}
