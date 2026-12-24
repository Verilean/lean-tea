module

public import LeanTea.Protobuf
public import LeanTea.Schema.Deriving
public meta import Lean.Elab.Deriving.Basic

public section

/-! # `deriving Protobuf`

A structure or an inductive with arguments becomes a `Protobuf.Message`,
an inductive without arguments an enum. The fields and their numbers are
the ones `deriving Schema` describes. -/

namespace LeanTea.Protobuf.Deriving

open Lean Elab Command Meta Term
open LeanTea.Schema.Deriving (ctorFields)

/-- A field that is a proof cannot be read from bytes. -/
private meta def noProofs (declName ctor : Name) : TermElabM Unit := do
  forallTelescopeReducing (← getConstInfoCtor ctor).type fun xs _ => do
    for x in xs do
      if (← inferType (← inferType x)).isProp then
        throwError "deriving Protobuf: {declName} has a field that is a proof; write its instance by hand"

/-- `out` with `values` put as fields 1, 2, … -/
private meta def putAll (values : List Term) : TermElabM Term := do
  let mut body ← `(pure ByteArray.empty)
  for (v, i) in values.zipIdx 1 do
    body ← `($body >>= LeanTea.Protobuf.put $(quote i) $v)
  return body

/-- `k x1 … xn` with the fields 1, 2, … read from `fs`. -/
private meta def getAll (fs : Ident) (n : Nat) (k : Array Ident → TermElabM Term) : TermElabM Term := do
  let xs := (Array.range n).map fun i => mkIdent (.mkSimple s!"x{i + 1}")
  let mut body ← `(pure $(← k xs))
  for i in (List.range n).reverse do
    body ← `(LeanTea.Protobuf.field $fs $(quote (i + 1)) >>= fun $(xs[i]!) => $body)
  return body

private meta def structInstance (declName : Name) (id : Term) : TermElabM Command := do
  let env ← getEnv
  for s in declName :: (← getAllParentStructures declName).toList do
    noProofs declName (getStructureCtor env s).name
  let fields := getStructureFieldsFlattened env declName (includeSubobjectFields := false)
  let s := mkIdent `s
  let fs := mkIdent `fs
  let put ← putAll (← fields.toList.mapM fun f => `($s.$(mkIdent f):ident))
  let get ← getAll fs fields.size fun xs => do
    let names := fields.map mkIdent
    `(({ $[$names:ident := $xs],* } : $id))
  `(instance : LeanTea.Protobuf.Message $id where
      body := fun ($s : $id) => $put
      ofFields := fun $fs => $get)

private meta def enumInstance (name : Term) (id : Term) (ctors : List Name) : TermElabM Command := do
  let cs := ctors.toArray.map mkCIdent
  let idx := (Array.range cs.size).map fun i => (quote i : Term)
  `(instance : LeanTea.Protobuf.Elem $id :=
      LeanTea.Protobuf.enumElem $name (fun a => match a with $[| $cs => $idx]*) #[$cs,*])

private meta def unionInstance (name : Term) (id : Term) (cases : List (Name × Nat)) : TermElabM Command := do
  let fs := mkIdent `fs
  let mut pats : Array Term := #[]
  let mut puts : Array Term := #[]
  let mut nums : Array Term := #[]
  let mut gets : Array Term := #[]
  for ((c, n), i) in cases.zipIdx 1 do
    let xs := (Array.range n).map fun i => mkIdent (.mkSimple s!"x{i + 1}")
    pats := pats.push (← `($(mkCIdent c) $xs*))
    puts := puts.push (← `($(← putAll (xs.toList.map (⟨·.raw⟩))) >>= fun b =>
      pure (LeanTea.Protobuf.putBytes $(quote i) b ByteArray.empty)))
    nums := nums.push (quote i)
    gets := gets.push (← getAll fs n fun xs => `($(mkCIdent c) $xs*))
  `(instance : LeanTea.Protobuf.Message $id where
      body := fun a => match a with $[| $pats => $puts]*
      ofFields := fun fields =>
        LeanTea.Protobuf.lastCase $name $(quote cases.length) fields >>= fun (c, $fs) =>
          match c with
          $[| $nums => $gets]*
          | _ => throw "protobuf: unknown case")

private meta def mkInstance (declName : Name) : TermElabM Command := do
  let indVal ← getConstInfoInduct declName
  if indVal.numParams != 0 || indVal.numIndices != 0 then
    throwError "deriving Protobuf: {declName} takes parameters; write its instance by hand"
  if indVal.isRec then
    throwError "deriving Protobuf: {declName} is recursive; write its instance by hand"
  if indVal.ctors.isEmpty then
    throwError "deriving Protobuf: {declName} has no constructors, so no value to write"
  let id : Term := mkCIdent declName
  let name : Term := quote declName.eraseMacroScopes.getString!
  if isStructure (← getEnv) declName then return ← structInstance declName id
  for c in indVal.ctors do noProofs declName c
  let cases ← indVal.ctors.mapM fun c => return (c, (← ctorFields c 0).length)
  if cases.all (·.2 == 0) then enumInstance name id indVal.ctors else unionInstance name id cases

meta def mkProtobufInstanceHandler (declNames : Array Name) : CommandElabM Bool := do
  for n in declNames do
    elabCommand (← liftTermElabM (mkInstance n))
  return true

meta initialize registerDerivingHandler ``LeanTea.Protobuf mkProtobufInstanceHandler

end LeanTea.Protobuf.Deriving
