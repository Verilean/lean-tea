module

public import LeanTea.Schema
public meta import Lean.Elab.Deriving.Basic

public section

/-! # `deriving Schema`

A structure becomes a record and an inductive an enum (no constructor
takes an argument) or a union. Field types need a `Schema` instance of
their own; a field whose type has none is a compile error at the
`deriving` line. -/

namespace LeanTea.Schema.Deriving

open Lean Elab Command Meta Term

/-- `x✝`-style binder names are not field names. `«type»` is `type`: the
    quotes are Lean syntax, not part of the name. -/
meta def fieldName (n : Name) (i : Nat) : String :=
  if n.hasMacroScopes || n.isAnonymous then s!"field{i}" else n.toString (escape := false)

/-- `(name, type)` for each argument of a constructor, after the parameters. -/
meta def ctorFields (ctor : Name) (numParams : Nat) : TermElabM (List (String × Term)) := do
  let info ← getConstInfoCtor ctor
  forallTelescopeReducing info.type fun xs _ => do
    let mut out := []
    for (x, i) in (xs.toList.drop numParams).zipIdx 1 do
      let decl ← x.fvarId!.getDecl
      if (← inferType decl.type).isProp then continue
      out := out ++ [(fieldName decl.userName i, ← PrettyPrinter.delab decl.type)]
    return out

/-- Whether `ToJson` writes the arguments of a constructor by position: it
    does when any of them has no name. -/
private meta def isPositional (ctor : Name) : TermElabM Bool := do
  forallTelescopeReducing (← getConstInfoCtor ctor).type fun xs _ =>
    xs.anyM fun x => return (← x.fvarId!.getUserName).hasMacroScopes

/-- The fields of a structure, those of the structures it extends among
    them, as `ToJson` writes them. -/
meta def structFields (declName : Name) : TermElabM (List (String × Term)) := do
  let env ← getEnv
  withLocalDeclD `s (mkConst declName) fun s => do
    let mut out := []
    for f in getStructureFieldsFlattened env declName (includeSubobjectFields := false) do
      let ty ← inferType (← mkProjection s f)
      if (← inferType ty).isProp then continue
      out := out ++ [(fieldName f 0, ← PrettyPrinter.delab ty)]
    return out

private meta def fieldTerms (fs : List (String × Term)) : TermElabM (Term × Term) := do
  let items ← fs.mapM fun (n, t) =>
    `(LeanTea.Schema.Field.mk $(quote n) (LeanTea.Schema.ty $t))
  let decls ← fs.mapM fun (_, t) => `(LeanTea.Schema.decls $t)
  return (← `([$(items.toArray),*]), ← `(List.flatten [$(decls.toArray),*]))

private meta def mkInstance (declName : Name) : TermElabM Command := do
  let indVal ← getConstInfoInduct declName
  if indVal.numParams != 0 || indVal.numIndices != 0 then
    throwError "deriving Schema: {declName} takes parameters; write its instance by hand"
  if indVal.isRec then
    throwError "deriving Schema: {declName} is recursive; write its instance by hand"
  if indVal.ctors.isEmpty then
    throwError "deriving Schema: {declName} has no constructors, so no value to describe"
  let name := quote declName.eraseMacroScopes.getString!
  let id := mkCIdent declName
  let decl ← if isStructure (← getEnv) declName then do
      let (items, inner) ← fieldTerms (← structFields declName)
      `(LeanTea.Schema.Decl.record $name $items :: $inner)
    else do
      let cases ← indVal.ctors.mapM fun c => do
        return (c.getString!, ← ctorFields c 0, ← isPositional c)
      if cases.all (·.2.1.isEmpty) then
        `([LeanTea.Schema.Decl.enum $name $(quote (cases.map (·.1)))])
      else
        let mut items := #[]
        let mut inner := #[]
        for (c, fs, positional) in cases do
          let (is, ds) ← fieldTerms fs
          items := items.push (← `(LeanTea.Schema.Case.mk $(quote c) $is $(quote positional)))
          inner := inner.push ds
        `(LeanTea.Schema.Decl.union $name [$items,*] :: List.flatten [$inner,*])
  `(instance : LeanTea.Schema $id where
      ty := .named $name
      decls := $decl)

meta def mkSchemaInstanceHandler (declNames : Array Name) : CommandElabM Bool := do
  for n in declNames do
    elabCommand (← liftTermElabM (mkInstance n))
  return true

meta initialize registerDerivingHandler ``LeanTea.Schema mkSchemaInstanceHandler

end LeanTea.Schema.Deriving
