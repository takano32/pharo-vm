"Ordinary classes only. Classes are removed and collected; new classes get their indexes in the class table. A send that
 was linked for instances of an old class then runs the old class's inherited method on instances of the new one.
 Every line of a send whose class lost its index to a new class should say: answers new."
| first second senders indexes gone fresh unused |
first := (Object << #StaleFirst package: 'Stale') install.
first compile: 'answer ^ #old printString'.
second := (Object << #StaleSecond package: 'Stale') install.
second compile: 'answer ^ #new printString'.
senders := (1 to: 8) collect: [ :i | | sender |
	sender := (Object << ('StaleSender' , i printString) asSymbol package: 'Stale') install.
	sender class compile: 'answerOf: anObject ^ anObject answer'.
	sender ].
Smalltalk garbageCollect.  "From here on the lowest free index is given out first."
gone := WeakArray new: 8.
indexes := (1 to: 8) collect: [ :i | | class |
	class := (first << ('StaleExample' , i printString) asSymbol package: 'Stale') install.
	100 timesRepeat: [ (senders at: i) answerOf: class new ].
	gone at: i put: class.
	class removeFromSystem.
	class basicIdentityHash ].
1 to: 8 do: [ :i | Undeclared removeKey: ('StaleExample' , i printString) asSymbol ifAbsent: [ ] ].
5 timesRepeat: [ Smalltalk garbageCollect ].
Stdio stdout << 'classes collected: ' << (gone count: [ :each | each isNil ]) printString << ' of 8'; lf; flush.
"A class takes an index when it gets its first instance, its metaclass when the class is made. A class without an
 instance now and then lets the others take the odd indexes too."
unused := OrderedCollection new.
fresh := (1 to: 300) collect: [ :i |
	i \\ 7 = 0 ifTrue: [ unused add: second newAnonymousSubclass ].
	second newAnonymousSubclass new ].
indexes withIndexDo: [ :index :i |
	(fresh detect: [ :each | each class basicIdentityHash = index ] ifNone: [ nil ]) ifNotNil: [ :each |
		Stdio stdout << 'index ' << index printString << ' has a new class: answers ' << ((senders at: i) answerOf: each); lf; flush ] ].
Smalltalk exit: 0
!
