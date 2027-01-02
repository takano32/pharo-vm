"Save the image with methods of 31 arguments in it, and with a process that waits inside one of them."
| pattern sum message |
pattern := [ :n | String streamContents: [ :s | 1 to: n do: [ :i | s << 'a' << i printString << ': a' << i printString << ' ' ] ] ].
message := [ :n | String streamContents: [ :s | 1 to: n do: [ :i | s << 'a' << i printString << ': ' << i printString << ' ' ] ] ].
sum := [ :n | String streamContents: [ :s | 1 to: n do: [ :i | s << '(a' << i printString << ' bitShift: ' << i printString << ') + ' ]. s << '0' ] ].
Object compile: (pattern value: 31) , ' ^ ' , (sum value: 31).
Object compile: 'sendMany ^ self ' , (message value: 31).
Object compile: 'waiting: semaphore ' , (pattern value: 30) , ' semaphore wait. Smalltalk globals at: #ManyAnswer put: ' , (sum value: 30).
Object compile: 'startWaiting ^ [ self waiting: (Smalltalk globals at: #ManySemaphore) ' , (message value: 30) , ' ] forkAt: 50'.
Smalltalk globals at: #ManySemaphore put: Semaphore new; at: #ManyAnswer put: nil.
Object new perform: #startWaiting.
