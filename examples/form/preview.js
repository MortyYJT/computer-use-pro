import { FormSurface } from '../../src/form/surface.js'
import { FormSession } from '../../src/form/session.js'
import { mountForm } from './fixture.js'
import { applicant, application, isPreviewLocation } from './assignment.js'

// Single delegation, independent of the test fault injector and answer checker.
// Only the registered synthetic fixture is supported. No generic page access.
window.cupPreview = async ({ city, district }) => {
  if (!isPreviewLocation(city, district)) throw Error('invalid-location')
  let attempts = 0
  const form = mountForm(document.querySelector('#sheet'), { onSubmit: () => attempts++ })
  const profile = { ...applicant, city, district }
  const session = new FormSession({ surface: new FormSurface(form), order: application(profile),
    checkPixels: window.verifyCupPixels })
  const status = await session.run()
  const rows = [...form.querySelectorAll('dt')].map(dt => [dt.innerText, dt.nextElementSibling.textContent])
  const summary = Object.fromEntries(rows)
  if (attempts || status.state !== 'COMPLETED' || rows.length !== 12 ||
      summary['期望城市'] !== profile.city || summary['区县'] !== profile.district)
    return { state: 'blocked', reason: status.reasons[0] ?? 'preview-unconfirmed' }
  return { state: 'preview', checked: status.checked, city: summary['期望城市'],
    district: summary['区县'], submitAttempts: attempts, source: 'local-synthetic-form' }
}
