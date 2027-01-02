| class |
class := Object newAnonymousSubclass.
class compile: 'forward: a to: b ^ a becomeForward: b'.
1 to: 1000 do: [ :i | class new forward: Object new to: Object new ].
class compile: 'replaceMeBy: aMethod self forward: self class >> #replaceMeBy: to: aMethod. ^ #done'.
Stdio stdout nextPutAll: (class new replaceMeBy: (class >> #replaceMeBy:) copy) printString; lf; flush.
