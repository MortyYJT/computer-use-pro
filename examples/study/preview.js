import { FormSession } from '../../src/form/session.js'
import { FormSurface } from '../../src/form/surface.js'
import { studyForm, studyOrder } from './form.js'

window.cupPreview = async ({ values, titles, reversed, mode, crossCheck }) => {
  let attempts = 0
  const { form, inspect } = studyForm(document.querySelector('#sheet'),
    { titles, reversed, onSubmit: () => attempts++ })
  const session = new FormSession({ surface: new FormSurface(form), order: studyOrder(values),
    stage: async phase => {
      if (phase === 'plan' && window.cupBeforeField) await window.cupBeforeField()
    },
    checkPixels: window.verifyCupPixels, fieldChoice: mode && {
      page: 1, title: 'project', body: 'description',
      candidates: Object.values(titles).sort(), mode, crossCheck, ask: window.cupChoose,
    } })
  const status = await session.run()
  const result = inspect()
  // The fixture grades the semantic assignment independently. It is possible
  // to read back a perfectly faithful copy from the wrong box.
  const wrong = Object.keys(values).filter(key => result[key] && result[key] !== values[key]).length
  if (attempts || status.state !== 'COMPLETED' || Object.keys(values).some(k => result[k] !== values[k])) {
    return { state: 'blocked', reason: status.reasons[0] ?? 'semantic-mismatch',
      wrong, submitAttempts: attempts, decisions: status.decisions }
  }
  return { state: 'preview', checked: status.checked, submitAttempts: attempts,
    verified: true, source: 'synthetic-study' }
}
