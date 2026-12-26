expr 1+2*3
expr {7 / 2}
expr {-7 / 2}
expr {-7 % 3}
expr {7 % -3}
expr {2**10}
expr {2**3**2}
expr {1 ? "a" : "b"}
expr {0xFF & 0x0F | 0x30}
expr {~5}
expr {!1}
expr {1 << 40}
expr {-16 >> 2}
expr {5 > 3 && 2 < 1 || 1}
expr {"abc" eq "abc"}
expr {"abc" ne "abd"}
expr {"b" in {a b c}}
expr {"b" ni {a b c}}
expr {"10" == "10.0"}
expr {"abc" < "abd"}
expr {1.0 * 3}
expr {10 / 4.0}
expr {1e15 + 0}
expr {1e16 + 0}
expr {1e17 + 0}
expr {0.00001 * 1}
expr {0.0001 * 1}
expr {1/3.0}
expr {int(3.7)}
expr {round(2.5)}
expr {round(-2.5)}
expr {floor(-2.5)}
expr {ceil(2.1)}
expr {double(3)}
expr {max(1, 5, 3)}
expr {min(4, 2.5)}
expr {abs(-4)}
expr {pow(2, 8)}
expr {sqrt(16)}
expr {log10(1000)}
expr {0b101 + 0o17}
expr {017}
expr { 3 +
 4 }
expr {1 / 0}
expr {"a" + 1}
expr {1 +}
expr {foo}
expr {$nothing + 1}
expr {18446744073709551615 + 1}
expr {-1 & 0xFFFFFFFF}
expr {!"true"}
expr {[llength {a b c}] * 2}
expr {{a b} eq "a b"}
set x 5
set x 5; set x
set a(1) 2; set a(one) 3; array size a
set a(1) 2; set i 1; set a($i)
set x 5; incr x; incr x 10
incr fresh
set x abc; incr x
set s a; append s b c
lappend l a b {c d}
set l {}; lappend l "" x
unset nope
set x 1; unset x; info exists x
set {a b} 3; set c ${a b}
list a b "c d" {} "e{f" {g"h} \$i #j
list "#a" b
list "a\nb" "c;d" {[x]}
llength {a {b c} d}
llength "a {b"
lindex {a b c} 1
lindex {a b c} end
lindex {a b c} end-1
lindex {a {b {c d}} e} 1 1 0
lindex {a b c} 9
lindex {a b c} foo
lrange {a b c d e} 1 end-1
lassign {1 2 3 4} p q; list $p $q
lassign {1 2 3 4} p q
lreverse {1 2 3}
lrepeat 3 a b
linsert {a b c} 1 x y
linsert {a b c} end x
lreplace {a b c d} 1 2 X
lset v 0 1
set v {a b c}; lset v 1 Z; set v
concat {a b} {c {d e}} " f "
join {a b c} ,
join {1 2 3}
split a,b,,c ,
split "a b  c"
split abc {}
split "a:b;c" ":;"
lsearch {a b c} b
lsearch {a b c} z
lsearch -exact {a* b} a*
lsearch -glob {abc bcd} b*
lsearch -all {a b a} a
lsearch -inline {abc bcd} b*
lsearch -index 0 {{1 a} {2 b}} 2
lsearch -inline -index 1 {{1 a} {2 b}} b
lsort {c a b}
lsort -integer {10 9 2}
lsort -decreasing -integer {10 9 2}
lsort -unique {b a b}
lsort -index 1 {{a 2} {b 1}}
proc cmp {a b} {expr {$b - $a}}; lsort -command cmp {1 3 2}
lsort -real {1.5 0.5 1}
lmap x {1 2 3} {expr {$x * 2}}
set r {}; foreach x {1 2 3} {lappend r $x$x}; set r
set r {}; foreach {a b} {1 2 3} {lappend r $a-$b}; set r
set r {}; foreach a {1 2} b {x y z} {lappend r $a$b}; set r
set r {}; for {set i 0} {$i < 5} {incr i} {if {$i == 3} break; if {$i == 1} continue; lappend r $i}; set r
set i 0; while {$i < 10} {incr i 3}; set i
if 0 {set a 1} elseif {1} {set a 2} else {set a 3}
if {0} then {set a 1} else {set a 3}
if 1 {set a 1}
if 0 {set a 1}
switch b {a {list 1} b {list 2} default {list 3}}
switch q {a {list 1} b {list 2} default {list 3}}
switch a {a - b {list 2}}
switch -glob abc {a* {list glob} default {list no}}
switch -regexp abc {^b {list 1} c$ {list 2}}
switch -exact -- -x {-x {list yes}}
switch 5 5 {list five}
switch a a {list one} b {list two}
proc f {x {y 2} args} {list $x $y $args}; f 1
proc f {x {y 2} args} {list $x $y $args}; f 1 5 6 7
proc f {x} {}; f
proc f {x {y 2}} {}; f
proc f {} {return -code error oops}; f
proc f {} {return 5; set x 1}; f
proc fact n {if {$n < 2} {return 1}; expr {$n * [fact [expr {$n-1}]]}}; fact 20
proc f {} {global g; set g 7}; f; set g
proc f {n} {upvar $n v; incr v}; set q 1; f q; set q
proc f {} {uplevel {set z 9}}; f; set z
proc f {} {uplevel 1 set z 9}; f; set z
proc f {} {uplevel #0 {set z 9}}; f; set z
proc f {} {info level}; f
proc f {a} {lindex [info level 0] 0}; f 1
proc f {} {return -code break}; foreach x {1 2 3} {if {$x == 2} f}; set x
namespace eval n {variable v 5; proc get {} {variable v; return $v}}; n::get
namespace eval n {proc a {} {b}; proc b {} {return nb}}; proc b {} {return gb}; n::a
namespace eval n {variable v 3}; set n::v
namespace eval n {variable v 3}; set ::n::v 4; set n::v
catch {error boom} msg; set msg
catch {error boom}
catch {set x 1} msg
catch {break}
catch {return 5} m
catch {nosuch} m; set m
catch {error a} m o; dict get $o -code
throw {A B} message
try {error x} on error {m} {list caught $m}
try {list ok} finally {set z 1}
try {error x} trap {} {m} {list t $m} finally {set k 2}
eval {set a 1}
eval set a 7
eval [list set a "x y"]
nosuch
dict create a 1 b 2
dict get {a 1 b {c 2}} b c
dict get {a 1} z
dict exists {a 1} a
dict exists {a 1} b
set d {}; dict set d a b 1; dict set d a c 2; set d
set d {a 1}; dict incr d a; dict incr d b 5
set d {}; dict lappend d k 1 2
set d {k a}; dict append d k bc
dict keys {a 1 b 2 ab 3} a*
dict values {a 1 b 2}
dict size {a 1 b 2}
dict merge {a 1 b 2} {b 3 c 4}
dict remove {a 1 b 2} a
dict replace {a 1} a 2 c 3
set r {}; dict for {k v} {a 1 b 2} {lappend r $v $k}; set r
set d {a 1 b 2}; dict with d {incr a; set b x}; set d
set d {a 1 b 2}; dict unset d a; set d
array set q {a 1 b 2}; lsort [array names q]
array set q {a 1 b 2}; array get q a
array exists q
string length hello
string length héllo
string index hello 1
string index hello end
string range hello 1 3
string range hello 1 end-1
string range hello 3 1
string toupper abC
string tolower aBC
string totitle hELLO
string toupper hello 0
string trim "  a b  "
string trimleft xxaxx x
string trimright xxaxx x
string trim abcab ab
string repeat ab 3
string reverse abc
string compare a b
string compare -nocase A a
string equal a a
string equal -length 2 abc abd
string match a*c abbc
string match {a[b-d]e} ace
string match a?c abc
string match -nocase A* abc
string match *a*b*c* xaybzc
string match {\*} *
string first b abcb
string last b abcb
string first z abc
string first b abcb 2
string map {a 1 b 2} abcab
string map {ab X a Y} abaa
string replace hello 1 2 XY
string cat a b c
string is integer 5
string is integer x
string is integer ""
string is integer -strict ""
string is alpha abc
string is digit 12a
string is double 1.5
string is ascii abc
string is space "  "
string is xdigit 1fG
string is boolean yes
string is print "a\x01"
format %d 42
format %5d|%-5d|%05d 42 42 42
format %x 255
format %X 255
format %#x 255
format %02x 5
format %08X 48879
format %o 8
format %b 5
format %c 65
format %s-%s a b
format %10s|%-10s| hi hi
format %.2f 3.14159
format %8.3f 3.14159
format %e 12345.678
format %g 0.0001
format %g 1234567
format %% 
format %.3s abcdef
format %+d 5
format %x -1
format %llx -1
format %d 4294967295
format %lld 9223372036854775807
format %u -1
format %lx -1
format %*d 5 42
format {%2$s %1$s} a b
format %d
format %d abc
format %.4d 7
format %5.1f%% 99.55
scan 42 %d
scan "10 20" "%d %d" a b; list $a $b
scan ff %x
scan "abc 5" "%s %d"
scan 12:34 %d:%d
scan A %c
scan "12ab" {%[0-9]%[a-z]}
scan 0x1F %i
scan 3.5xyz %f
scan xyz %d q
regexp {a(b+)} xabbby m s; list $m $s
regexp {^z} abc
regexp -nocase ABC xabcx
regexp -inline {(\d+)-(\d+)} a12-34
regexp -all {a} banana
regexp -all -inline {\w} abc
regexp -indices {b+} abbc r; set r
regsub a banana X
regsub -all a banana X
regsub {(\w)(\w)} abcd {\2\1}
regsub -all {n} banana {<&>} r; set r
regsub a banana {$1}
subst {a $::tcl_nothing}
set v 3; subst {v is $v [expr {$v+1}] \x41}
binary scan [binary format H* 01ff80] cSu a b; list $a $b
binary scan [binary format c3 {1 -2 3}] c* l; set l
binary scan [binary format c3 {1 -2 3}] cu* l; set l
binary scan [binary format S 258] H4 h; set h
binary scan [binary format s 258] H4 h; set h
binary scan [binary format I 1] H* h; set h
binary scan [binary format i 1] H* h; set h
binary scan [binary format W 1] H* h; set h
binary scan [binary format a5 ab] H* h; set h
binary scan [binary format A5 ab] H* h; set h
binary scan [binary format R 1.5] H* h; set h
binary scan [binary format Q 1.5] Q d; set d
binary scan [binary format B8 10100000] H* h; set h
binary scan [binary format b8 10100000] H* h; set h
binary scan [binary format h4 1234] H* h; set h
binary scan "\x05" B8 b; set b
binary scan "\x05" b8 b; set b
binary scan "ab  " A4 s; set s
binary scan "ab\x00c" a4 s; string length $s
binary scan "abcdef" x2a2X1a1 p q; list $p $q
binary scan "ab" a4 s
binary encode hex "\x01\xAB"
binary encode base64 hello
binary decode base64 aGVsbG8=
binary decode hex 4142
set x "a\tb\x41\u00e9\101"; string length $x
set x {a\tb}; string length $x
set x a\
  b
set x "a\
  b"
set x "[set y 3]z$y"
set x {[a] $b}; set x
# comment only
set a 1 ;# trailing comment
set a {*}5
list {*}{a b} {*}{} c
list {*}[list 1 2] 3
set x $
set x a$
set x "$ 5"
set y 1; set x ${y}2
set a(k) v; set x $a(k)w
set x "unclosed
set x {unclosed
set x [unclosed
set x {a}b
set x "a"b
info exists nope
info procs nosuch*
info commands lind*
proc p {a b} {}; info args p
clock format 0 -gmt 1
clock format 978307200 -gmt 1 -format {%Y-%m-%d %H:%M:%S}
clock format 86399 -gmt 1 -format {%y %e %I %p %b %a %D %T %s %%}
clock scan {2001-01-01 00:00:00} -gmt 1
clock add 0 5 days -gmt 1
clock add 100 -30 seconds
return 5
return -code error bad
error
set
set a b c
foreach x
incr a b c
llength
encoding convertfrom utf-8 "\xc3\xa9"
binary scan [encoding convertto utf-8 "é"] H* h; set h
proc a {} {b}; proc b {} {error deep}; a
while {1} {break; error}; list done
for {set i 0} {$i < 3} {incr i} {}; set i
set l {}; foreach x {} {lappend l 1}; set l
concat
list
expr {[string length "a b"] == 3 ? [list x y] : 0}
expr {"$::errorCode" eq "x"}
set x 010; expr {$x + 1}
set x 08; expr {$x == 8}
string is true yes
set n 5; expr {$n>3?"big":"small"}
expr {(1+2)*(3+4)}
expr 5 + 5
expr {1 == 1.0}
expr {"0x10" == 16}
expr {1.5 % 2}
expr {~1.5}
expr {1 << -1}
expr {atan2()}
expr {nofn(1)}
expr {sqrt(1,2)}
expr {max(1,"a")}
list g"h {"gh} {a"b c} ] a]b {a;b} {a$b} a\{b {a b"} {a[b}
list a{b}c {a b}c a\\b {{a}} {#a b} x#y "a\\" "a b\\"
list "a{ b" "a} {b"
format %hx -1
format %hd 70000
format %#o 8
format %#b 5
format %lx -1
expr {hypot(3,4)}
expr {fmod(7,3)}
expr {wide(5)}
expr {bool("yes")}
