module

public import LeanTea.Markdown.Ast
public import LeanTea.Markdown.Inline
public import LeanTea.Markdown.Parser
public import LeanTea.Markdown.Render
public import LeanTea.Markdown.Theme

public section

/-! # LeanTea.Markdown — top-level entry points

A focused Markdown subset compiled to typed `LeanTea.Html`. See the
individual sub-modules for the AST, parser, and renderer details.

Quick usage:

```lean
open LeanTea.Markdown

let doc  := Parser.parse "# Hello\n\nWorld."
let html := Render.documentToHtml doc
-- `html.render` produces the HTML string.
```
-/

namespace LeanTea.Markdown

/-- Parse + render in one step. -/
def renderHtml (src : String) : LeanTea.Html :=
  Render.documentToHtml (Parser.parse src)

end LeanTea.Markdown
