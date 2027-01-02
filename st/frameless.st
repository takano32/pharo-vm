| class old blocks run |
class := Object newAnonymousSubclass.
class addInstVarNamed: 'x'.
class compile: 'x: anObject x := anObject'.
class compile: 'block ^ [ x ]'.
old := class new x: 1; yourself.
blocks := (1 to: 1000) collect: [ :i | old block ].
run := [ :block | block value ].
blocks do: [ :each | run value: each ].
old becomeForward: (class new x: 2; yourself).
Stdio stdout nextPutAll: (run value: blocks last) printString; lf; flush.
