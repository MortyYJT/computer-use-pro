import { ActionGate } from './action-gate.js'
import { VersionedTask } from './versioned-task.js'

// Share one controller across the host's entry points. This is a local
// experiment, not a system-wide lock on desktop input.
export function createController() {
  let active = null
  let disposed = false

  function start(factory) {
    if (disposed) throw Error('Controller is disposed')
    if (active) throw Error('A desktop task is already active')
    const task = factory(() => {
      if (active === task) active = null
    })
    active = task
    return task
  }

  return {
    // Keep the original low-level experiment separate from versioned tasks.
    createTask() {
      return start(release => {
        const gate = new ActionGate()
        return {
          gate,
          close() {
            gate.stop()
            release()
          },
        }
      })
    },
    createVersionedTask(options) {
      return start(release => new VersionedTask(options, release))
    },
    dispose() {
      disposed = true
      active?.close()
      active = null
    },
  }
}
