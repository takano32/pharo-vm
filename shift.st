"Some methods go into machine code first, so that what follows lands elsewhere than in another launch.
 Arguments: <how many bytes of bytecode-ish filler, any number> <reps> <percent>; only the first is for this script."
| args n |
args := Smalltalk commandLine arguments.
n := (args at: args size - 2) asInteger.
1 to: n do: [ :k |
	Object compile: 'lpFiller' , k asString , ' | a | a := self. ' , (String streamContents: [ :s | k * 5 \\ 8 * 3 timesRepeat: [ s nextPutAll: ' a := a yourself.' ] ]) , ' ^ a'.
	5 timesRepeat: [ nil perform: ('lpFiller' , k asString) asSymbol ] ].
