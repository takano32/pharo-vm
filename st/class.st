| old new object name |
old := Object newAnonymousSubclass. old compile: 'name ^ #old'.
new := Object newAnonymousSubclass. new compile: 'name ^ #new'.
object := old new.
name := [ :anObject | anObject name ].
1 to: 1000 do: [ :i | name value: object ].
old becomeForward: new.
Stdio stdout nextPutAll: { object class == new. object perform: #name. name value: object } printString; lf; flush.
