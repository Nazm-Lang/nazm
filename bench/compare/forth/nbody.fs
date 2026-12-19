3.141592653589793e fconstant pi-c
pi-c pi-c f* 4e f* fconstant solar-mass
365.24e fconstant days-per-year
0.01e fconstant step

5 constant nb
create bodies nb 7 * floats allot

\ a body is seven floats: x y z vx vy vz mass
: body-at ( i -- a ) 7 floats * bodies + ;
: x  ( a -- a' ) ;
: y  ( a -- a' ) 1 floats + ;
: z  ( a -- a' ) 2 floats + ;
: vx ( a -- a' ) 3 floats + ;
: vy ( a -- a' ) 4 floats + ;
: vz ( a -- a' ) 5 floats + ;
: mass ( a -- a' ) 6 floats + ;

: set-body-at ( i -- ) ( F: x y z vx vy vz mass -- )
  body-at >r r@ mass f! r@ vz f! r@ vy f! r@ vx f! r@ z f! r@ y f! r> x f! ;

: init-bodies
  0e 0e 0e 0e 0e 0e solar-mass 0 set-body-at
  4.84143144246472090e+00 -1.16032004402742839e+00 -1.03622044471123109e-01
  1.66007664274403694e-03 days-per-year f* 7.69901118419740425e-03 days-per-year f*
  -6.90460016972063023e-05 days-per-year f* 9.54791938424326609e-04 solar-mass f* 1 set-body-at
  8.34336671824457987e+00 4.12479856412430479e+00 -4.03523417114321381e-01
  -2.76742510726862411e-03 days-per-year f* 4.99852801234917238e-03 days-per-year f*
  2.30417297573763929e-05 days-per-year f* 2.85885980666130812e-04 solar-mass f* 2 set-body-at
  1.28943695621391310e+01 -1.51111514016986312e+01 -2.23307578892655734e-01
  2.96460137564761618e-03 days-per-year f* 2.37847173959480950e-03 days-per-year f*
  -2.96589568540237556e-05 days-per-year f* 4.36624404335156298e-05 solar-mass f* 3 set-body-at
  1.53796971148509165e+01 -2.59193146099879641e+01 1.79258772950371181e-01
  2.68067772490389322e-03 days-per-year f* 1.62824170038242295e-03 days-per-year f*
  -9.51592254519715870e-05 days-per-year f* 5.15138902046611451e-05 solar-mass f* 4 set-body-at ;

fvariable px  fvariable py  fvariable pz
fvariable e
fvariable dx  fvariable dy  fvariable dz  fvariable d2  fvariable mag

: add-momentum { a -- }
  a vx f@ a mass f@ f* px f@ f+ px f!
  a vy f@ a mass f@ f* py f@ f+ py f!
  a vz f@ a mass f@ f* pz f@ f+ pz f! ;

: offset-momentum
  0e px f!  0e py f!  0e pz f!
  nb 0 do i body-at add-momentum loop
  px f@ fnegate solar-mass f/ 0 body-at vx f!
  py f@ fnegate solar-mass f/ 0 body-at vy f!
  pz f@ fnegate solar-mass f/ 0 body-at vz f! ;

: diffs { a b -- }
  a x f@ b x f@ f- dx f!
  a y f@ b y f@ f- dy f!
  a z f@ b z f@ f- dz f! ;

: dist2 ( F: -- d2 ) dx f@ fdup f* dy f@ fdup f* f+ dz f@ fdup f* f+ ;

: body-at-energy { a -- }
  0.5e a mass f@ f* a vx f@ fdup f* a vy f@ fdup f* f+ a vz f@ fdup f* f+ f*
  e f@ f+ e f! ;

: pair-energy { a b -- }
  a b diffs
  e f@ a mass f@ b mass f@ f* dist2 fsqrt f/ f- e f! ;

: energy ( F: -- e )
  0e e f!
  nb 0 do
    i body-at body-at-energy
    nb i 1+ ?do j body-at i body-at pair-energy loop
  loop
  e f@ ;

: pair-advance { a b -- }
  a b diffs
  dist2 d2 f!
  step d2 f@ d2 f@ fsqrt f* f/ mag f!
  a vx f@ dx f@ b mass f@ f* mag f@ f* f- a vx f!
  a vy f@ dy f@ b mass f@ f* mag f@ f* f- a vy f!
  a vz f@ dz f@ b mass f@ f* mag f@ f* f- a vz f!
  b vx f@ dx f@ a mass f@ f* mag f@ f* f+ b vx f!
  b vy f@ dy f@ a mass f@ f* mag f@ f* f+ b vy f!
  b vz f@ dz f@ a mass f@ f* mag f@ f* f+ b vz f! ;

: move-body-at { a -- }
  a x f@ step a vx f@ f* f+ a x f!
  a y f@ step a vy f@ f* f+ a y f!
  a z f@ step a vz f@ f* f+ a z f! ;

: advance
  nb 0 do nb i 1+ ?do j body-at i body-at pair-advance loop loop
  nb 0 do i body-at move-body-at loop ;

\ 9 digits after the point; 12 significant digits are ample for these magnitudes
: .energy ( F: e -- ) 12 9 1 f>str-rdp type cr ;

: steps ( -- n ) next-arg dup 0= if 2drop 1000 else 0 0 2swap >number 2drop drop then ;

: main
  init-bodies
  offset-momentum
  energy .energy
  steps 0 ?do advance loop
  energy .energy ;

main
bye
