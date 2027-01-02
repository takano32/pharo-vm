"Load the methods of the Tonel files of a directory (the last argument) that differ from the ones in the image, and save it."
| out count |
out := Stdio stdout. count := 0.
(Smalltalk commandLine arguments last asFileReference files sorted: [ :a :b | a basename < b basename ]) do: [ :file |
	(TonelParser parseString: file contents) flattened do: [ :definition |
		definition isMethodDefinition
			ifTrue: [ | class method |
				class := Smalltalk globals at: definition className asSymbol.
				definition classIsMeta ifTrue: [ class := class class ].
				method := class compiledMethodAt: definition selector asSymbol ifAbsent: [ nil ].
				(method isNotNil and: [ method sourceCode withInternalLineEndings = definition source withInternalLineEndings ]) ifFalse: [
					class compile: definition source classified: definition category.
					count := count + 1.
					out nextPutAll: definition className; nextPutAll: '>>'; nextPutAll: definition selector; lf ] ]
			ifFalse: [ definition isClassDefinition ifTrue: [
				(Smalltalk globals includesKey: definition className asSymbol) ifFalse: [ definition load ] ] ] ] ].
out nextPutAll: count printString; nextPutAll: ' methods loaded'; lf; flush.
