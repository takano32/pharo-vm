"Run test classes and packages named in the last argument (separated by commas); every test that does not pass gets a line."
| out all |
out := Stdio stdout.
(Smalltalk commandLine arguments last substrings: ',') do: [ :name | | classes result |
	classes := (Smalltalk globals includesKey: name asSymbol)
		ifTrue: [ { Smalltalk globals at: name asSymbol } ]
		ifFalse: [ (PackageOrganizer default packageNamed: name) definedClasses select: [ :each | each isTestCase and: [ each isAbstract not ] ] ].
	all := TestSuite named: name.
	(classes asArray sorted: [ :a :b | a name < b name ]) do: [ :each | each addToSuiteFromSelectors: all ].
	result := all run.
	out nextPutAll: name; nextPutAll: ': '; nextPutAll: result printString; lf.
	(result failures asArray , result errors asArray collect: [ :each | each printString ]) sorted do: [ :each | out nextPutAll: 'BAD '; nextPutAll: each; lf ].
	name = 'OCManyArgumentsTest' ifTrue: [ (result failures asArray , result errors asArray) do: [ :each |
		[ each runCase ] on: Error, TestFailure do: [ :e | out nextPutAll: each printString, ' ', e class name, ' ', e messageText asString; lf. (e signalerContext stack first: 12) do: [ :c | out nextPutAll: '   ', c printString; lf ] ] ] ].
	out flush ].
