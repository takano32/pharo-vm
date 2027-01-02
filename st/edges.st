"Neighbours of the four cases: each line says what it should answer."
| out f a b i j run pic classes objects |
out := [ :label :value | Stdio stdout nextPutAll: label; nextPutAll: ': '; nextPutAll: value printString; lf; flush ].
#(#/ #// #\\ #quo: #rem:) do: [ :op |
	f := Object newAnonymousSubclass.
	f compile: 'a: a b: b ^ [ a ' , op , ' b ] on: ZeroDivide do: [ :e | #ZeroDivide ]'.
	1 to: 1000 do: [ :k | f new a: k b: 1 ].
	out value: op , ' (five times ZeroDivide, then -1 and minVal by -1)' value: ({ 0. 5. -5. SmallInteger maxVal. SmallInteger minVal } collect: [ :x | f new a: x b: 0 ]) , { f new a: 7 b: -7. f new a: SmallInteger minVal b: -1 } ].
"two-way become of two classes"
a := Object newAnonymousSubclass. a compile: 'm ^ #a'.
b := Object newAnonymousSubclass. b compile: 'm ^ #b'.
i := a new. j := b new.
run := [ :x | x m ].
1 to: 1000 do: [ :k | run value: i ].
a become: b.
out value: 'two-way, linked send = perform' value: { run value: i. i perform: #m. run value: j. j perform: #m }.
"a polymorphic cache, after many classes (indices above 4096)"
classes := (1 to: 4200) collect: [ :k | | c | c := Object newAnonymousSubclass. c basicIdentityHash. c ].
classes do: [ :c | c new ].
classes := classes last: 4.
classes doWithIndex: [ :c :k | c compile: 'polySend ^ ' , k printString ].
b := Object newAnonymousSubclass. b compile: 'polySend ^ #new'. "before the sends are linked: installing a method unlinks them"
objects := classes collect: [ :c | c new ].
1 to: 20000000 do: [ :k | Array new: 10 ]. "a young method is not put in a polymorphic cache"
pic := [ :x | x polySend ].
1 to: 1000 do: [ :k | objects do: [ :o | pic value: o ] ].
out value: 'class index above 4096' value: classes last basicIdentityHash > 4096.
classes last becomeForward: b.
out value: 'polymorphic (1 2 3 #new)' value: (objects collect: [ :o | pic value: o ]).
Smalltalk garbageCollect.
out value: 'after a full collection (1 2 3 #new)' value: (objects collect: [ :o | pic value: o ]).
