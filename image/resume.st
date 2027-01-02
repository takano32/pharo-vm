"In the image of save.st: call the method, and let the waiting process go on."
| out expected |
out := Stdio stdout.
expected := [ :n | (1 to: n) sum: [ :i | i bitShift: i ] ].
out nextPutAll: 'arguments the VM takes: ', Smalltalk vm maxNumberOfArguments printString; lf; flush.
(Smalltalk globals at: #ManySemaphore) signal. Processor yield.
out nextPutAll: 'the waiting process: ', ((Smalltalk globals at: #ManyAnswer) = (expected value: 30)) printString; lf; flush.
out nextPutAll: 'the send: ', ((1 to: 10000) allSatisfy: [ :i | (Object new perform: #sendMany) = (expected value: 31) ]) printString; lf; flush.
