import { ActionGate } from './action-gate.js'

// Share one controller across the host's entry points. This is a local
// experiment, not a system-wide lock on desktop input.
export function createController() {
  let active = null
  let disposed = false
  return {
    createTask() {
      if (disposed) throw Error('Controller is disposed')
      if (active) throw Error('A desktop task is already active')
      const gate = new ActionGate()
      active = gate
      return {
        gate,
        close() {
          gate.stop()
          if (active === gate) active = null
        },
      }
    },
    dispose() {
      disposed = true
      active?.stop()
      active = null
    },
  }
}
