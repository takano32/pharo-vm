"Everyday work in a Pharo image, cut into phases: looking for code, saving a method,
 opening a browser, running tests, recompiling. Every phase starts with a line
   PHASE <name> <microsecond clock> <scavenges> <ms in them> <full collections> <ms in them> <selector table built: 0 or 1>
 and ends where the next one starts; a phase whose name starts with - is preparation and is not counted.
 After a phase the map of the JIT's code zone is written (primitive 253), for the names of the machine code.
 Arguments: <directory for the maps> <group>...   groups: search save browser tests compiler
 The method for primitive 253 is compiled and never installed: installing the first method of a session makes
 every scavenge about twenty times heavier,
 and the phases before `save` are meant to run in the state of an image that just started."
| out args mapDir groups phase dumpMap constituentsMethod wanted scratch sources runTests organizer |
out := Stdio stdout.
args := Smalltalk commandLine arguments.
mapDir := args at: (args indexOf: (args detect: [ :a | a endsWith: 'jobs-pharo.st' ])) + 1.
groups := args copyAfter: mapDir.
wanted := [ :name | groups includes: name ].
constituentsMethod := OpalCompiler new class: Object; source: 'lpCogCodeConstituents
	<primitive: 253>
	^ nil'; compile.
phase := [ :name |
	out nextPutAll: 'PHASE ' , name , ' ' , Time microsecondClockValue printString.
	#(9 10 7 8) do: [ :index | out nextPutAll: ' ' , (Smalltalk vm parameterAt: index) printString ].
	out nextPutAll: ((Symbol classPool at: #SelectorTable) ifNil: [ ' 0' ] ifNotNil: [ ' 1' ]); lf; flush ].
dumpMap := [ :name | | constituents path |
	phase value: '-map'.
	constituents := constituentsMethod valueWithReceiver: nil arguments: #(  ).
	path := mapDir , '/' , name , '.map'.
	(File named: path) writeStreamDo: [ :map |
		map truncate.
		constituents ifNotNil: [
			1 to: constituents size - 1 by: 2 do: [ :i | | what label |
				what := constituents at: i.
				label := (what isKindOf: CompiledCode)
					ifTrue: [ (what methodClass ifNil: [ '(no class)' ] ifNotNil: [ :class | class name ]) , '>>' , (what selector ifNil: [ '(no selector)' ]) ]
					ifFalse: [ what printString ].
				map nextPutAll: ('at ' , ((constituents at: i + 1) printStringRadix: 16) , ' ' , label , String lf) asByteArray ] ] ].
	out nextPutAll: 'MAP ' , name , ' ' , path; lf; flush ].
organizer := PackageOrganizer default.
runTests := [ :packageName | | classes suite result |
	classes := ((organizer packageNamed: packageName) definedClasses select: [ :each | each isTestCase and: [ each isAbstract not ] ]) asArray.
	classes sort: [ :a :b | a name < b name ].
	suite := TestSuite named: packageName.
	classes do: [ :each | suite addTest: each suite ].
	phase value: 'tests-' , packageName.
	result := suite run.
	dumpMap value: 'tests-' , packageName.
	out nextPutAll: 'TESTS ' , packageName , ' ran ' , result runCount printString , ' failed ' , result failureCount printString , ' errors ' , result errorCount printString; lf; flush ].

(wanted value: 'search') ifTrue: [
	phase value: 'senders'.
	#(#printOn: #at:put: #do: #name #value: #add:) do: [ :each | SystemNavigation default allSendersOf: each ].
	dumpMap value: 'senders'.
	phase value: 'implementors'.
	1 to: 20 do: [ :i | #(#printOn: #at:put: #do: #name #value: #add:) do: [ :each | SystemNavigation default allImplementorsOf: each ] ].
	dumpMap value: 'implementors'.
	phase value: 'references'.
	#(#OrderedCollection #Object #String #Smalltalk) do: [ :each | SystemNavigation default allReferencesTo: (Smalltalk globals associationAt: each) ].
	dumpMap value: 'references'.
	phase value: 'source-search'.
	out nextPutAll: 'FOUND ' , (SystemNavigation default allMethodsWithSourceString: 'microsecondClockValue' matchCase: true) size printString; lf.
	dumpMap value: 'source-search' ].

(wanted value: 'tests') ifTrue: [
	#('Kernel-Tests' 'Collections-Sequenceable-Tests' 'Collections-Strings-Tests' 'Collections-Unordered-Tests' 'AST-Core-Tests' 'OpalCompiler-Tests')
		do: [ :each | (groups includes: 'only:' , each) | (groups noneSatisfy: [ :g | g beginsWith: 'only:' ]) ifTrue: [ runTests value: each ] ] ].

(wanted value: 'browser') ifTrue: [ | browsers |
	phase value: 'browser-first'.
	browsers := OrderedCollection new.
	browsers add: (ClyFullBrowserMorph openOnClass: OrderedCollection).
	3 timesRepeat: [ World doOneCycle ].
	dumpMap value: 'browser-first'.
	phase value: 'browser-again'.
	#(#String #Dictionary #Integer #Object #Morph) do: [ :each |
		browsers add: (ClyFullBrowserMorph openOnClass: (Smalltalk globals at: each)).
		3 timesRepeat: [ World doOneCycle ] ].
	dumpMap value: 'browser-again'.
	phase value: '-close'.
	browsers do: [ :each | each window delete ] ].

(wanted value: 'save') ifTrue: [
	phase value: '-class'.
	scratch := (Object << #LPSpeedMapScratch) package: 'LPSpeedMap'; install.
	sources := (1 to: 300) collect: [ :i |
		'scratch' , i printString , ': anArgument
	| sum items |
	sum := 0.
	items := OrderedCollection new.
	1 to: anArgument do: [ :index |
		items add: index * ' , i printString , '.
		(index \\ 3 = 0 and: [ index isPrime ]) ifTrue: [ sum := sum + (items inject: 0 into: [ :a :b | a + b ]) ] ].
	^ sum printString , self class name , ''' , i printString , '''' ].
	phase value: 'compile-only'.
	sources do: [ :each | OpalCompiler new class: scratch; source: each; compile ].
	dumpMap value: 'compile-only'.
	phase value: 'save-first'.
	scratch compile: sources first classified: 'scratch'.
	phase value: 'save'.
	sources allButFirst do: [ :each | scratch compile: each classified: 'scratch' ].
	dumpMap value: 'save'.
	phase value: 'save-again'.
	sources do: [ :each | scratch compile: each classified: 'scratch' ].
	dumpMap value: 'save-again' ].

(wanted value: 'compiler') ifTrue: [
	phase value: 'recompile'.
	#('Collections-Sequenceable' 'Collections-Unordered') do: [ :each |
		(organizer packageNamed: each) definedClasses do: [ :class | class recompile ] ].
	dumpMap value: 'recompile' ].
phase value: 'end'.
