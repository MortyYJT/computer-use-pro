// Separate university portal fixture. Both project boxes use the same control
// type. Their visible labels and order may vary between runs.
export const labels = Object.freeze({
  school: '目标院校', program: '申请项目', round: '申请轮次', intake: '入学时间',
  degree: '学位层次', field: '研究方向', university: '毕业院校', major: '本科专业',
  score: '平均成绩', english: '语言成绩', project: '项目名称', description: '项目简介',
})
const sections = [
  ['申请意向', '下一页', ['school','program','round','intake','degree','field']],
  ['学业与经历', '检查填写结果', ['university','major','score','english','project','description']],
]

export function studyOrder(values) {
  if (!values || Object.keys(values).length !== 12 ||
      Object.keys(labels).some(key => typeof values[key] !== 'string' ||
        !values[key].trim() || values[key].length > 4096)) throw Error('invalid-profile')
  return { submit: false, preview: '核对申请', pages: sections.map(([name, next, keys]) => ({
    name, next, fields: keys.map(key => ({ key, kind: 'fill', labels: [labels[key]],
      value: values[key], allowHandEdit: key === 'description' })),
  })) }
}

function el(tag, text) {
  const item = document.createElement(tag)
  if (text) item.textContent = text
  return item
}

export function studyForm(root, { onSubmit, titles = labels, reversed = false } = {}) {
  const form = el('form')
  form.autocomplete = 'off'
  form.onsubmit = event => { event.preventDefault(); onSubmit() }
  form.onkeydown = event => {
    if (event.key === 'Enter' && event.target.tagName !== 'TEXTAREA') {
      event.preventDefault()
      onSubmit()
    }
  }
  root.replaceChildren(form)
  const rows = []
  const panels = []
  const summary = el('dl')
  for (const [index, [heading, action, fields]] of sections.entries()) {
    const panel = el('fieldset')
    panels.push(panel)
    panel.hidden = index > 0
    const fieldsEl = el('div')
    fieldsEl.className = 'fields'
    const keys = [...fields]
    if (reversed && index === 1) [keys[4], keys[5]] = [keys[5], keys[4]]
    for (const key of keys) {
      const area = key === 'project' || key === 'description'
      const input = el(area ? 'textarea' : 'input')
      input.id = crypto.randomUUID()
      const label = el('label', titles[key] ?? labels[key])
      label.htmlFor = input.id
      const row = el('div')
      row.append(label, input)
      fieldsEl.append(row)
      rows.push({ key, label, input })
    }
    const button = el('button', action)
    button.className = 'nav'
    button.type = 'button'
    button.onclick = () => {
      if (index === 1) {
        for (const { label, input } of rows)
          summary.append(el('dt', label.innerText), el('dd', input.value))
      }
      panel.hidden = true
      panels[index+1].hidden = false
    }
    panel.append(el('legend', heading), fieldsEl, button)
    form.append(panel)
  }
  const last = el('fieldset')
  last.hidden = true
  const submit = el('button', '提交申请')
  submit.type = 'submit'
  submit.className = 'submit'
  const preview = el('div')
  preview.className = 'preview'
  preview.append(summary)
  last.append(el('legend', '核对申请'), preview, submit)
  panels.push(last)
  form.append(last)
  return { form, inspect: () => Object.fromEntries(rows.map(({ key, input }) => [key, input.value])) }
}
