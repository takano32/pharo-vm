"
I test methods and blocks with more than 15 arguments, up to the 31 that the header of a compiled method can count.

The code under test is generated, in classes that are in no package, so that an image on a VM that stops at 15 arguments can load me: there, I only test that the compiler refuses the code.

Each argument gets a fresh Array that holds its index, and the generated code adds the indices up with a different weight for each argument: a lost argument, or two that are swapped, change the sum.
"
Class {
	#name : 'OCManyArgumentsTest',
	#superclass : 'TestCase',
	#instVars : [
		'targetClass',
		'subclass'
	],
	#category : 'OpalCompiler-Tests-Misc',
	#package : 'OpalCompiler-Tests',
	#tag : 'Misc'
}

{ #category : 'helpers' }
OCManyArgumentsTest >> argumentsOf: count [

	^ (1 to: count) collect: [ :index | Array with: index ] as: Array
]

{ #category : 'helpers' }
OCManyArgumentsTest >> assertRefused: aBlock [

	self
		should: aBlock
		raise: Error
		withExceptionDo: [ :error |
			self assert: (error messageText includesSubstring: 'Too many arguments') ]
]

{ #category : 'helpers' }
OCManyArgumentsTest >> blockWith: count body: aString [

	^ String streamContents: [ :stream |
		  stream nextPut: $[.
		  1 to: count do: [ :index | stream nextPutAll: ' :a'; print: index ].
		  stream nextPutAll: ' | '; nextPutAll: aString; nextPutAll: ' ]' ]
]

{ #category : 'helpers' }
OCManyArgumentsTest >> compile: aString with: count in: aClass [
	"Compile a method with count arguments a1, a2... and the body aString"

	aClass compile: (self messageWith: count) , '
	' , aString
]

{ #category : 'helpers' }
OCManyArgumentsTest >> countsDo: aBlock [
	"The counts around the old limit, and the new one"

	self forAll: #( 15 16 17 31 ) do: aBlock
]

{ #category : 'helpers' }
OCManyArgumentsTest >> elementsMessageWith: count [
	"Answer a message that passes the elements of the collection arguments"

	^ String streamContents: [ :stream |
		  1 to: count do: [ :index |
			  stream nextPut: $a; print: index; nextPutAll: ': (arguments at: '; print: index; nextPutAll: ') ' ] ]
]

{ #category : 'helpers' }
OCManyArgumentsTest >> forAll: counts do: aBlock [

	Smalltalk vm maxNumberOfArguments >= 31 ifFalse: [ ^ self skip: 'The VM stops at 15 arguments' ].
	counts do: aBlock
]

{ #category : 'helpers' }
OCManyArgumentsTest >> freshMessageWith: count [
	"Answer a message whose arguments are made while it is sent"

	^ String streamContents: [ :stream |
		  1 to: count do: [ :index |
			  stream nextPut: $a; print: index; nextPutAll: ': (Array with: '; print: index; nextPutAll: ') ' ] ]
]

{ #category : 'helpers' }
OCManyArgumentsTest >> interpreted: aString [
	"The JIT does not compile a method with this many literals, so the interpreter keeps running it"

	^ String streamContents: [ :stream |
		  stream nextPutAll: 'a1 ifNil: [ '.
		  1 to: 100 do: [ :index | stream nextPutAll: 'a2 foo: #literal'; print: index; nextPutAll: '. ' ].
		  stream nextPutAll: ' ]. '; nextPutAll: aString ]
]

{ #category : 'helpers' }
OCManyArgumentsTest >> messageWith: count [
	"Answer 'a1: a1 a2: a2...', that is the pattern of a method, and also a message that passes its arguments on"

	^ String streamContents: [ :stream |
		  1 to: count do: [ :index |
			  stream nextPut: $a; print: index; nextPutAll: ': a'; print: index; space ] ]
]

{ #category : 'helpers' }
OCManyArgumentsTest >> passingCountsDo: aBlock [
	"A method that passes all its arguments on, to a message or to a block, has them in its frame
	 twice. The 56 slots of the largest frame have room for 27."

	self forAll: #( 15 16 17 27 ) do: aBlock
]

{ #category : 'helpers' }
OCManyArgumentsTest >> selectorWith: count [

	^ (String streamContents: [ :stream |
		   1 to: count do: [ :index | stream nextPut: $a; print: index; nextPut: $: ] ]) asSymbol
]

{ #category : 'running' }
OCManyArgumentsTest >> setUp [

	super setUp.
	targetClass := Object newAnonymousSubclass.
	subclass := targetClass newAnonymousSubclass
]

{ #category : 'helpers' }
OCManyArgumentsTest >> should: count answer: aValue [
	"Send the message often enough that the JIT compiles the method"

	| receiver |
	receiver := subclass new.
	1000 timesRepeat: [
		self
			assert: (receiver perform: (self selectorWith: count) withArguments: (self argumentsOf: count))
			equals: aValue ]
]

{ #category : 'helpers' }
OCManyArgumentsTest >> sumOf: count [
	"Answer the value of the expression of #weightedSum:"

	^ (1 to: count) sum: [ :index | index bitShift: index ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testBlock [

	self countsDo: [ :count |
		| block |
		block := targetClass compiler evaluate:
			         (self blockWith: count body: (self weightedSum: count)).
		self assert: block numArgs equals: count.
		self assert: block compiledBlock numArgs equals: count.
		1000 timesRepeat: [
			self
				assert: (block valueWithArguments: (self argumentsOf: count))
				equals: (self sumOf: count) ].
		self
			should: [ block valueWithArguments: (self argumentsOf: count - 1) ]
			raise: Error ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testContext [

	self countsDo: [ :count |
		self compile: '^ thisContext copy' with: count in: targetClass.
		#( 1 100 ) do: [ :times |
			| context |
			times timesRepeat: [
				context := subclass new
					           perform: (self selectorWith: count)
					           withArguments: (self argumentsOf: count) ].
			self assert: context numArgs equals: count.
			self assert: context arguments equals: (self argumentsOf: count) ] ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testDeepRecursion [
	"The frames do not fit in one stack page, nor in all of them"

	self passingCountsDo: [ :count |
		self
			compile: 'a1 first > 20000 ifTrue: [ ^ ' , (self weightedSum: count) , ' ].
	a1 at: 1 put: a1 first + 1.
	^ (self ' , (self messageWith: count) , ') + ' , (self weightedSum: count) , ' - (' , (self weightedSum: count) , ')'
			with: count
			in: targetClass.
		self
			assert: (subclass new
					 perform: (self selectorWith: count)
					 withArguments: (self argumentsOf: count))
			equals: (self sumOf: count) - 2 + (20001 * 2) ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testDoesNotUnderstand [

	targetClass compile: 'doesNotUnderstand: aMessage
	^ aMessage'.
	self countsDo: [ :count |
		targetClass compile: 'sendWith: arguments
	^ self ' , (self elementsMessageWith: count).
		1000 timesRepeat: [
			| message |
			message := subclass new sendWith: (self argumentsOf: count).
			self assert: message selector equals: (self selectorWith: count).
			self assert: message arguments equals: (self argumentsOf: count) ] ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testEnsureAndUnwind [
	"Leave the method by an exception. Its unwind block reads the arguments after that."

	self passingCountsDo: [ :count |
		self
			compile: '^ [ [ self error: ''leave'' ] ensure: [ a1 at: 1 put: ' , (self weightedSum: count) , ' ] ]
		on: Error
		do: [ :error | error return: a1 ]'
			with: count
			in: targetClass.
		self should: count answer: { (self sumOf: count) } ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testFlag [
	"The flag bit is between the bits of the argument count"

	self countsDo: [ :count |
		| method |
		self compile: '^ self' with: count in: targetClass.
		method := (targetClass >> (self selectorWith: count)) copy.
		method setFlag.
		self assert: method flag.
		self assert: method numArgs equals: count.
		method clearFlag.
		self deny: method flag.
		self assert: method numArgs equals: count ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testGarbageCollection [
	"Only the frame holds the arguments while they move"

	self countsDo: [ :count |
		self
			compile: 'Smalltalk garbageCollectMost; garbageCollectMost.
	a1 first = 0 ifFalse: [ Smalltalk garbageCollect ].
	^ ' , (self weightedSum: count)
			with: count
			in: targetClass.
		targetClass compile: 'send
	^ self ' , (self freshMessageWith: count).
		5 timesRepeat: [
			self assert: subclass new send equals: (self sumOf: count) ] ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testHeader [
	"The bits of the count do not touch the ones around them"

	0 to: 31 do: [ :count |
		{ 0. 16r10FFFFFF } do: [ :others |
			| header code |
			header := (CompiledCode headerBitsForNumArgs: count) + others.
			code := CompiledMethod basicNew: 4 header: (header bitClear: 16r7FFF).
			self assert: code numArgs equals: count.
			self assert: code header + (others bitAnd: 16r7FFF) equals: header ] ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testInterpretedAndCompiled [
	"The caller and the callee, each in the interpreter and in machine code"

	self passingCountsDo: [ :count |
		{
			[ :source | source ].
			[ :source | self interpreted: source ] } do: [ :callee |
			self
				compile: (callee value: '^ ' , (self weightedSum: count))
				with: count
				in: targetClass.
			{
				[ :source | source ].
				[ :source | self interpreted: source ] } do: [ :caller |
				self
					compile: (caller value: '^ super ' , (self messageWith: count))
					with: count
					in: subclass.
				self should: count answer: (self sumOf: count) ] ] ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testManyReceivers [
	"An inline cache for one class, then for a few, then for many"

	self countsDo: [ :count |
		| receivers |
		targetClass compile: 'sendTo: receiver with: arguments
	^ receiver ' , (self elementsMessageWith: count).
		receivers := (1 to: 12) collect: [ :index |
			             | class |
			             class := Object newAnonymousSubclass.
			             self
				             compile: '^ ' , (self weightedSum: count) , ' + ' , index printString
				             with: count
				             in: class.
			             class new ].
		#( 1 3 12 ) do: [ :classes |
			100 timesRepeat: [
				1 to: classes do: [ :index |
					self
						assert: (subclass new
								 sendTo: (receivers at: index)
								 with: (self argumentsOf: count))
						equals: (self sumOf: count) + index ] ] ] ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testMethod [

	self countsDo: [ :count |
		self compile: '^ ' , (self weightedSum: count) with: count in: targetClass.
		self assert: (targetClass >> (self selectorWith: count)) numArgs equals: count.
		self should: count answer: (self sumOf: count).
		targetClass compile: 'sendWith: arguments
	^ self ' , (self elementsMessageWith: count).
		1000 timesRepeat: [
			self
				assert: (subclass new sendWith: (self argumentsOf: count))
				equals: (self sumOf: count) ] ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testNonLocalReturn [

	self passingCountsDo: [ :count |
		"out of a block in the method"
		self
			compile: '#( 1 ) do: [ :each | ^ ' , (self weightedSum: count) , ' ]'
			with: count
			in: targetClass.
		self should: count answer: (self sumOf: count).
		"out of a block that has the arguments"
		targetClass compile: 'returnWith: arguments
	' , (self blockWith: count body: '^ ' , (self weightedSum: count)) , ' valueWithArguments: arguments'.
		1000 timesRepeat: [
			self
				assert: (subclass new returnWith: (self argumentsOf: count))
				equals: (self sumOf: count) ] ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testSimulation [
	"The image runs the code itself, as the debugger does"

	self passingCountsDo: [ :count |
		| result |
		self compile: '^ ' , (self weightedSum: count) with: count in: targetClass.
		self compile: '^ super ' , (self messageWith: count) with: count in: subclass.
		result := Context runSimulated: [
			          subclass new
				          perform: (self selectorWith: count)
				          withArguments: (self argumentsOf: count) ].
		self assert: result equals: (self sumOf: count) ]
]

{ #category : 'tests' }
OCManyArgumentsTest >> testTooManyArguments [

	| count |
	count := Smalltalk vm maxNumberOfArguments + 1.
	self assertRefused: [ self compile: '^ a1' with: count in: targetClass ].
	self assertRefused: [ targetClass compiler evaluate: (self blockWith: count body: 'a1') ]
]

{ #category : 'helpers' }
OCManyArgumentsTest >> weightedSum: count [

	^ String streamContents: [ :stream |
		  (1 to: count)
			  do: [ :index |
				  stream nextPutAll: '(a'; print: index; nextPutAll: ' first bitShift: '; print: index; nextPut: $) ]
			  separatedBy: [ stream nextPutAll: ' + ' ] ]
]
