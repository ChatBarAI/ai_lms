import { readFileSync } from "node:fs"
import vm from "node:vm"

const controllers = new URL("../../../app/javascript/controllers/", import.meta.url)
const read = (file) => readFileSync(new URL(file, controllers), "utf8").replace(/^import .*\n/gm, "")

// Loads a module's top-level declarations into a vm context so later scripts can use them.
export function loadShared(file, context) {
  vm.runInContext(read(file).replace(/^export /gm, ""), context)
}

// Loads an avatar tutor controller into a vm context, after the shared code it uses.
// Imports are stripped, so the context supplies Controller and any browser globals.
export function loadAvatarTutor(file, context) {
  loadShared("status_message.js", context)
  loadShared("avatar_tutor_base.js", context)
  return loadController(file, context)
}

// Loads a controller file's default-exported class into a vm context and returns it.
export function loadController(file, context) {
  return vm.runInContext(read(file).replace("export default class", "globalThis.LoadedController = class"), context)
}
