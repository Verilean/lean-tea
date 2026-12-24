module

public import LeanTea
public import Breezehollow.Game

public section

/-! # breezehollow — an anime-style open-world demo on three.js

```
$ lake exe breezehollow            # http://localhost:8010/
$ lake exe breezehollow --dev      # recompile World.leanjs on every request
```

The game client is `World.leanjs`: Lean-shaped source that this
server compiles to an ES module at startup (`Breezehollow.Game`) and
serves as `/world.js`. `page.html` is the HUD plus an import map that
pulls three.js from a CDN; the module imports `three`, the bloom
post-processing addons and the glTF loader by bare name. `/heroine.glb`
is the player character, built in Blender by `tools/heroine-vrm/`. -/

open LeanTea LeanTea.Net.Http LeanTea.Net.Server

namespace BreezehollowServe

def jsResponse (js : String) : Response := {
  status := .ok,
  headers := #[("content-type", "application/javascript; charset=utf-8"), ("cache-control", "no-store")],
  body := js.toUTF8 }

def handler (pageProv : Template.Provider) (world : IO (String × Bool)) : Handler := fun req => do
  match req.path with
  | "/" =>
    let (_, isError) ← world
    let banner :=
      if isError then "<pre style=\"position:fixed;top:0;left:0;right:0;z-index:9;margin:0;padding:8px;background:#b42318;color:#fff\">LeanJs compile error — see /world.js</pre>"
      else ""
    return Response.html .ok (← (← pageProv).renderFlat [("errorBanner", banner)])
  | "/world.js" => return jsResponse (← world).1
  | "/heroine.glb" =>
    let bytes ← IO.FS.readBinFile (← Breezehollow.findFile "heroine.glb")
    return { status := .ok,
             headers := #[("content-type", "model/gltf-binary"), ("cache-control", "no-cache")],
             body := bytes }
  | "/favicon.ico" => return { status := .noContent }
  | _ => return Response.notFound

private structure Args where
  port : UInt16 := 8010
  host : String := "127.0.0.1"
  dev  : Bool := false

private partial def parseArgs : List String → Args → Args
  | "--port" :: v :: rest, a => parseArgs rest { a with port := (v.toNat?.getD 8010).toUInt16 }
  | "--host" :: v :: rest, a => parseArgs rest { a with host := v }
  | "--dev" :: rest, a       => parseArgs rest { a with dev := true }
  | _ :: rest, a             => parseArgs rest a
  | [], a                    => a

def serveMain (args : List String) : IO Unit := do
  let a := parseArgs args {}
  let pageProv ← Template.mkProvider "examples/Breezehollow/page.html" a.dev
  let first ← Breezehollow.compileWorld
  if first.2 then IO.eprintln s!"breezehollow: {first.1}"
  let world : IO (String × Bool) := if a.dev then Breezehollow.compileWorld else pure first
  IO.println s!"breezehollow: http://{a.host}:{a.port}/{if a.dev then "  [dev: recompiles World.leanjs per request]" else ""}"
  -- concurrent: a browser keeps keep-alive connections open, which would
  -- block a one-connection-at-a-time server for every other client
  serveConcurrent a.port a.host (handler pageProv world)

end BreezehollowServe

def main (args : List String) : IO Unit := BreezehollowServe.serveMain args
