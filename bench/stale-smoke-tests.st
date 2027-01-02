"Three ways: a full collection after each test; none; a full collection, then the VM is told to forget the selectors of the smoke tests."
| selectors |
selectors := Set new.
#(SmokeScriptVerifierTest SmokeSampleInstanceVerifierTest) do: [ :name | | c |
	c := (Smalltalk at: name) new smokeTestClass.
	[ c == TestCase ] whileFalse: [ selectors addAll: c selectors; addAll: c class selectors. c := c superclass ] ].
#(collect none collectAndForget) do: [ :how | | bad ran |
	bad := Bag new. ran := 0.
	1 to: 6 do: [ :i |
		#(SmokeScriptVerifierTest SmokeSampleInstanceVerifierTest) do: [ :name |
			((Smalltalk at: name) suite tests) do: [ :t | | r |
				r := t run. ran := ran + 1.
				(r failures asArray , r errors asArray) do: [ :f | bad add: t selector ].
				how = #none ifFalse: [ Smalltalk garbageCollect ].
				how = #collectAndForget ifTrue: [ selectors do: [ :s | s flushCache ] ] ] ] ].
	Stdio stdout << how << ': ran ' << ran printString << ', not passed: ' << bad size printString; lf; flush ].
Smalltalk exit: 0
!
