"Run the test classes named in the last argument (separated by commas); every test that does not pass gets a line."
| out result |
out := Stdio stdout.
(Smalltalk commandLine arguments last substrings: ',') do: [ :name |
	result := (Smalltalk globals at: name asSymbol) buildSuite run.
	out nextPutAll: name; nextPutAll: ': '; nextPutAll: result printString; lf.
	result failures do: [ :each | out nextPutAll: 'fail '; nextPutAll: each printString; lf ].
	result errors do: [ :each | out nextPutAll: 'error '; nextPutAll: each printString; lf ].
	out flush ].
