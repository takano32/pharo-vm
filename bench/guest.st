"Linux inside Pharo (linux-pharo): translate the kernel, boot it to busybox's shell as tools/boot/boot.st does, and then
 run one task again and again, so that the processor's counters can watch it from outside.
 Read after llvm2pharo's load.st. Environment: LINUX_PHARO_SRC, _BITCODE, _SECTIONS, _INITRD as for boot.sh;
 LP_TASK (loop: four nested shell loops of ten; grep: grep -c over /bench), LP_SECONDS (how long to repeat it).
 Prints READY when the repeating starts, one line 'STEP <task> <CPU us> <wall us>' a run, and DONE."
[
Metacello new
	baseline: 'LinuxPharo';
	repository: 'tonel://' , (OSEnvironment current at: 'LINUX_PHARO_SRC');
	load ]
	on: MetacelloNotification
	do: [ :notification | notification resume ].
Smalltalk at: #LPBenchConsole ifAbsent: [
	(WriteStream << #LPBenchConsole) package: 'LPBench'; install.
	(Smalltalk at: #LPBenchConsole) compile: 'size
	^ self position'.
	(Smalltalk at: #LPBenchConsole) compile: 'waitFor: aString after: from seconds: seconds
	| deadline at |
	deadline := Time millisecondClockValue + (seconds * 1000).
	[ Time millisecondClockValue < deadline ] whileTrue: [
		at := self originalContents indexOfSubCollection: aString startingAt: from + 1.
		(at > 0 and: [ at + aString size - 1 <= self position ]) ifTrue: [ ^ at ].
		(Delay forMilliseconds: 2) wait ].
	^ nil' ].
!
| out env compiler machineClass machine console cpu step started task seconds lines |
out := Stdio stdout. env := OSEnvironment current.
task := env at: 'LP_TASK' ifAbsent: [ 'loop' ].
seconds := (env at: 'LP_SECONDS' ifAbsent: [ '10' ]) asInteger.
lines := Dictionary new.
lines at: 'loop' put: 'for a in 0 1 2 3 4 5 6 7 8 9; do for b in 0 1 2 3 4 5 6 7 8 9; do for c in 0 1 2 3 4 5 6 7 8 9; do for d in 0 1 2 3 4 5 6 7 8 9; do :; done; done; done; done'.
lines at: 'grep' put: 'grep -c clocksource /bench'.
started := Time millisecondClockValue.
compiler := L2PModuleCompiler new.
compiler memorySize: 64 * 1024 * 1024; layoutFile: (env at: 'LINUX_PHARO_SECTIONS'); machineSuperclass: LPKernelMachine; stubUnsupported: true.
machineClass := compiler compile: (L2PBitcodeReader readFile: (env at: 'LINUX_PHARO_BITCODE')).
out nextPutAll: 'TRANSLATE_MS ' , (Time millisecondClockValue - started) printString; lf; flush.
out nextPutAll: 'VM code ' , (Smalltalk vm parameterAt: 46) printString; lf; flush.
cpu := [ ('/proc/thread-self/schedstat' asFileReference readStreamDo: [ :s | s contents ]) substrings first asInteger // 1000 ].
console := (Smalltalk at: #LPBenchConsole) on: (String new: 65536).
machine := machineClass new.
machine commandLine: 'console=pharo rdinit=/bin/sh'.
machine initrd: ((env at: 'LINUX_PHARO_INITRD') asFileReference binaryReadStreamDo: [ :s | s upToEnd ]).
machine output: console.
step := [ :name :line | | from c0 t0 c t |
	from := console size. c0 := cpu value. t0 := Time microsecondClockValue.
	machine type: line asByteArray , #[ 10 ].
	(console waitFor: '/ # ' after: from seconds: 900) ifNil: [
		out nextPutAll: 'NO PROMPT after ' , line; lf; nextPutAll: (console contents last: (1500 min: console contents size)); lf; flush. Smalltalk exit: 1 ].
	t := Time microsecondClockValue - t0. c := cpu value - c0.
	out nextPutAll: 'STEP ' , name , ' ' , c printString , ' ' , t printString; lf; flush.
	console contents allButFirst: from ].
[ [ | deadline |
machine start: 'start_kernel' withArguments: #(  ).
(console waitFor: '/ # ' after: 0 seconds: 900) ifNil: [ out nextPutAll: 'NO BOOT ' , (console contents last: (1500 min: console contents size)); lf; flush. Smalltalk exit: 1 ].
out nextPutAll: 'OUTPUT ' , (step value: 'warm-' , task value: (lines at: task)); lf.
step value: 'warm-' , task value: (lines at: task).
out nextPutAll: 'READY ' , (Time millisecondClockValue - started) printString; lf; flush.
deadline := Time millisecondClockValue + (seconds * 1000).
[ Time millisecondClockValue < deadline ] whileTrue: [ step value: task value: (lines at: task) ].
out nextPutAll: 'DONE'; lf; flush.
Smalltalk exit: 0 ] on: Error do: [ :e | out nextPutAll: 'ERROR ' , e description; lf. e signalerContext shortDebugStackOn: out. out flush. Smalltalk exit: 1 ] ] forkAt: 70
!
