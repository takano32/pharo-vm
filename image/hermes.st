"Hermes writes the header of a method itself, when it loads the method: compare it with what the compiler writes."
| out |
out := Stdio stdout.
#( HEMethod HECompiledBlock ) do: [ :name |
	out nextPutAll: name; nextPutAll: ': '; nextPutAll: ((0 to: 31) allSatisfy: [ :count | | exported header |
		exported := (Smalltalk globals at: name) new.
		#( encoderClassName EncoderForSistaV1 numTemps 31 hasPrimitive 0 literals #() ) pairsDo: [ :variable :value | exported instVarNamed: variable put: value ].
		exported instVarNamed: 'numArgs' put: count.
		header := exported headerFor: Smalltalk globals.
		header = ((CompiledMethod headerFlagForEncoder: EncoderForSistaV1) + (CompiledCode headerBitsForNumArgs: count) + (31 bitShift: 18)) ]) printString; lf ].
out flush.
