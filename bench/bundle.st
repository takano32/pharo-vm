"Two things an image does for its developer, each timed once a launch, in milliseconds: eighteen large classes are
 compiled again, and the tests of some packages run (the counts show that they all did)."
| out time result |
out := Stdio stdout.
time := [ :name :block | | start | start := Time microsecondClockValue. block value.
	out nextPutAll: 'ms '; nextPutAll: name; nextPutAll: ' '; print: (Time microsecondClockValue - start) // 1000; lf; flush ].
time value: 'recompile' value: [
	(#(OrderedCollection Dictionary Set Array String Symbol ByteString Interval Bag SortedCollection Collection
		SequenceableCollection ReadStream WriteStream OCParser OCScanner OCMethodNode OCASTTranslator) collect: [ :n | self class environment at: n ifAbsent: [ nil ] ])
		reject: [ :c | c isNil ] thenDo: [ :c | c recompile ] ].
result := #(0 0 0).
time value: 'tests' value: [
	((self class environment allClasses select: [ :c | (c inheritsFrom: TestCase) and: [ c isAbstract not and: [
		#('Collections-Unordered-Tests' 'Collections-Sequenceable-Tests' 'Collections-Strings-Tests' 'Collections-Streams-Tests' 'Collections-Support-Tests') includes: c packageName ] ] ])
		asSortedCollection: [ :a :b | a name <= b name ])
		do: [ :c | | r | r := c buildSuite run. result := { result first + r runCount. result second + r failureCount. result third + r errorCount } ] ].
out nextPutAll: 'ran '; print: result first; nextPutAll: ' failures '; print: result second; nextPutAll: ' errors '; print: result third; lf; flush.
