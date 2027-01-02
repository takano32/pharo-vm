"Load the methods of the Tonel files of a directory (the last argument) that differ from the ones in the image, and the classes that it does not have."
| out count |
out := Stdio stdout. count := 0.
(Smalltalk commandLine arguments last asFileReference files sorted: [ :a :b | a basename < b basename ]) do: [ :file | | definitions |
	definitions := (TonelParser parseString: file contents) flattened select: [ :each | each isMethodDefinition or: [ each isClassDefinition ] ].
	(Smalltalk globals includesKey: definitions first className asSymbol) ifFalse: [ | loader |
		loader := MCPackageLoader new.
		definitions do: [ :each | loader addDefinition: each ].
		loader load.
		out nextPutAll: definitions first className; lf ].
	(definitions select: [ :each | each isMethodDefinition ]) do: [ :definition | | class method |
		class := Smalltalk globals at: definition className asSymbol.
		definition classIsMeta ifTrue: [ class := class class ].
		method := class compiledMethodAt: definition selector asSymbol ifAbsent: [ nil ].
		(method isNotNil and: [ method sourceCode withInternalLineEndings = definition source withInternalLineEndings ]) ifFalse: [
			class compile: definition source classified: definition category.
			count := count + 1.
			out nextPutAll: definition className; nextPutAll: '>>'; nextPutAll: definition selector; lf ] ] ].
out nextPutAll: count printString; nextPutAll: ' methods loaded'; lf; flush.
