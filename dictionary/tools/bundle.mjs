import { readFileSync, readdirSync } from "node:fs"

export function read(path) {
  return readFileSync(new URL("../" + path, import.meta.url), "utf8")
}

export function notices() {
  const licenses = readdirSync(new URL("../licenses/", import.meta.url)).filter(name => name.endsWith(".txt")).sort()
  return ["NOTICE", "LICENSE", ...licenses.map(name => "licenses/" + name)]
    .map(path => path + "\n\n" + read(path).trim()).join("\n\n") + "\n"
}
