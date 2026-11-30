; font.g -- TrueType fonts for TEXT, read by the assembler (included by gfx.g)
;
; The outlines become part of the program as they are, curve by curve, and the fragment
; shader draws them: any size and angle, and the same pixels and widths everywhere.
; One block of data has all fonts of the program:
;
;	dd number of fonts, where the curves start, number of curve entries, 0
;	for each font:
;		dd kind (6 pen, 7 outline), units per em, ascent, descent, line gap, half pen width, 0, 0
;		for each of the characters 32..383:
;			dd first entry, dw number of segments or curves, advance, left, top, right, bottom
;	the curve entries, four dw each: a segment x0,y0,x1,y1, or a curve x0,y0,x1,y1 x2,y2,0,0
;
; Coordinates are in font units, y points down, 0 is the baseline. Those of a TrueType font are
; doubled: points that are only implied, halfway between two others, are whole numbers then.
; Not done: kerning, hinting, ligatures, characters above 383.

?NFONT = 1				; font 0 is the built-in one
?FONTBLOB = -1
?NCURVE = 0				; entries of the fonts so far
?ffile = 0
?ftable = 0
?fcurve = 0
?fsize = 0
?fpoint = 0
define FFILE ffile
define FTABLE ftable
define FCURVE fcurve
define FSIZE fsize
define FPOINT fpoint
?FV = 0
?FHEAD = 0
?FHHEA = 0
?FMAXP = 0
?FLOCA = 0
?FGLYF = 0
?FHMTX = 0
?FCMAP = 0
?FLONG = 0
?FNHM = 0
?FGID = 0
?FCOUNT = 0
?FPART = 0
define FAREA
?FX0 = 0
?FY0 = 0
?FX1 = 0
?FY1 = 0
?FX2 = 0
?FY2 = 0
?FGA = 0
?FGB = 0
?FGC = 0
?FGD = 0
?FGX = 0
?FGY = 0
?on_ = 0

calminstruction u16 o			; big-endian numbers of the file -> FV
	load	FV, FAREA:o, 2
	compute FV, ((FV shl 8) and 0FF00h) or (FV shr 8)
end calminstruction

calminstruction s16 o
	load	FV, FAREA:o, 2
	compute FV, ((FV shl 8) and 0FF00h) or (FV shr 8)
	check	FV >= 8000h
	jno	done
	compute FV, FV - 10000h
  done:
end calminstruction

calminstruction u32 o
	load	FV, FAREA:o, 4
	compute FV, (FV bswap 4)
end calminstruction

calminstruction font_curve		; FX0..FY2 -> two entries
	emit	8, (FX0 and 0FFFFh) + ((-FY0) and 0FFFFh) shl 16 + (FX1 and 0FFFFh) shl 32 + ((-FY1) and 0FFFFh) shl 48
	emit	8, (FX2 and 0FFFFh) + ((-FY2) and 0FFFFh) shl 16
	compute FCOUNT, FCOUNT+1
end calminstruction

; contours of the glyph FGID, transformed by FGA..FGY, as curves into the current area
calminstruction font_outline
	local	o, n, c, i, k, f, r, e, x, y, p, first, last, a, sx, sy, on, start, t
	; where it is
	check	FLONG
	jyes	long
	compute o, FLOCA + FGID*2
	call	u16, o
	compute i, FV*2
	compute o, o+2
	call	u16, o
	compute e, FV*2
	jump	found
  long: compute o, FLOCA + FGID*4
	call	u32, o
	compute i, FV
	compute o, o+4
	call	u32, o
	compute e, FV
 found: check	i = e
	jyes	done
	compute o, FGLYF + i
	call	s16, o
	compute c, FV
	check	c < 0
	jyes	composite

	; flags, x, y of all points
	compute p, o + 10 + 2*c
	compute k, p - 2
	call	u16, k
	compute n, FV + 1
	call	u16, p
	compute p, p + 2 + FV
	compute i, 0
 flag:	check	i < n
	jno	xs
	load	f, FAREA:p, 1
	compute p, p+1
	compute r, 0
	check	f and 8
	jno	same
	load	r, FAREA:p, 1
	compute p, p+1
 same:	arrange a, FPOINT.i.=f
	publish a, f
	compute i, i+1
	compute r, r-1
	check	r >= 0
	jyes	same
	jump	flag
 xs:	compute i, 0
	compute x, 0
 xnext: check	i < n
	jno	ys
	arrange a, FPOINT.i.=f
	compute f, a
	check	f and 2
	jyes	xbyte
	check	f and 16
	jyes	xset
	call	s16, p
	compute p, p+2
	compute x, x + FV
	jump	xset
 xbyte: load	r, FAREA:p, 1
	compute p, p+1
	check	f and 16
	jyes	xplus
	compute r, -r
 xplus: compute x, x + r
 xset:	arrange a, FPOINT.i.=x
	publish a, x
	compute i, i+1
	jump	xnext
 ys:	compute i, 0
	compute y, 0
 ynext: check	i < n
	jno	contours
	arrange a, FPOINT.i.=f
	compute f, a
	check	f and 4
	jyes	ybyte
	check	f and 32
	jyes	yset
	call	s16, p
	compute p, p+2
	compute y, y + FV
	jump	yset
 ybyte: load	r, FAREA:p, 1
	compute p, p+1
	check	f and 32
	jyes	yplus
	compute r, -r
 yplus: compute y, y + r
 yset:	arrange a, FPOINT.i.=y
	publish a, y
	compute i, i+1
	jump	ynext

contours:
	compute first, 0
	compute k, 0
 contour:
	check	k < c
	jno	done
	compute p, o + 10 + 2*k
	call	u16, p
	compute last, FV
	compute k, k+1
	check	last > first
	jno	cnext
	; start at a point on the curve, or between two that are not
	compute i, first
	call	font_point, i
	check	on_ and 1
	jyes	onfirst
	compute sx, FX2
	compute sy, FY2
	call	font_point, last
	check	on_ and 1
	jyes	begin_
	compute FX2, (FX2 + sx) / 2
	compute FY2, (FY2 + sy) / 2
 begin_:
	compute FX0, FX2
	compute FY0, FY2
	compute sx, FX2
	compute sy, FY2
	compute start, first
	jump	walk
 onfirst:
	compute FX0, FX2
	compute FY0, FY2
	compute sx, FX2
	compute sy, FY2
	compute start, first+1
 walk:	; FX0 is on the curve; what comes?
	compute i, start
 step:	check	i > last
	jyes	close_
	call	font_point, i
	compute i, i+1
	check	on_ and 1
	jno	off
 line:	check	FX2 = FX0 & FY2 = FY0
	jyes	step
	compute FX1, (FX0 + FX2) / 2
	compute FY1, (FY0 + FY2) / 2
	call	font_curve
	compute FX0, FX2
	compute FY0, FY2
	jump	step
 off:	compute FX1, FX2
	compute FY1, FY2
	check	i > last
	jyes	toend
	call	font_point, i
	check	on_ and 1
	jyes	full
	compute FX2, (FX1 + FX2) / 2
	compute FY2, (FY1 + FY2) / 2
	jump	quad
 full:	compute i, i+1
 quad:	call	font_curve
	compute FX0, FX2
	compute FY0, FY2
	jump	step
 toend: compute FX2, sx
	compute FY2, sy
	call	font_curve
	jump	cnext
 close_:
	check	FX0 = sx & FY0 = sy
	jyes	cnext
	compute FX2, sx
	compute FY2, sy
	compute FX1, (FX0 + FX2) / 2
	compute FY1, (FY0 + FY2) / 2
	call	font_curve
 cnext: compute first, last+1
	jump	contour

	; a glyph made of others: they wait on FPART
composite:
	compute p, o + 10
 part:	call	u16, p
	compute f, FV
	compute p, p+2
	call	u16, p
	compute a, FV
	compute p, p+2
	check	f and 1
	jyes	words
	load	x, FAREA:p, 1
	compute p, p+1
	load	y, FAREA:p, 1
	compute p, p+1
	compute x, (x xor 80h) - 80h
	compute y, (y xor 80h) - 80h
	jump	placed
 words: call	s16, p
	compute x, FV
	compute p, p+2
	call	s16, p
	compute y, FV
	compute p, p+2
 placed:
	compute sx, 16384
	compute sy, 16384
	compute e, 0
	compute t, 0
	check	f and 8
	jno	two
	call	s16, p
	compute sx, FV
	compute sy, FV
	compute p, p+2
	jump	add_
 two:	check	f and 40h
	jno	four
	call	s16, p
	compute sx, FV
	compute p, p+2
	call	s16, p
	compute sy, FV
	compute p, p+2
	jump	add_
 four:	check	f and 80h
	jno	add_
	call	s16, p
	compute sx, FV
	compute p, p+2
	call	s16, p
	compute e, FV
	compute p, p+2
	call	s16, p
	compute t, FV
	compute p, p+2
	call	s16, p
	compute sy, FV
	compute p, p+2
 add_:	; offset and matrix within this glyph's own
	compute first, FGX + (x*FGA + y*FGC) / 8192
	compute last, FGY + (x*FGB + y*FGD) / 8192
	compute i, (sx*FGA + e*FGC) / 16384
	compute n, (sx*FGB + e*FGD) / 16384
	compute k, (t*FGA + sy*FGC) / 16384
	compute r, (t*FGB + sy*FGD) / 16384
	take	FPART, a
	take	FPART, first
	take	FPART, last
	take	FPART, i
	take	FPART, n
	take	FPART, k
	take	FPART, r
	check	f and 20h
	jyes	part
  done:
end calminstruction

calminstruction font_point i		; point i, transformed -> FX2, FY2, on_
	local	a, x, y
	arrange a, FPOINT.i.=f
	compute on_, a
	arrange a, FPOINT.i.=x
	compute x, a
	arrange a, FPOINT.i.=y
	compute y, a
	compute FX2, 2*x + FGX
	compute FY2, 2*y + FGY
	check	FGA = 16384 & FGD = 16384 & FGB = 0 & FGC = 0
	jyes	done
	compute FX2, (x*FGA + y*FGC) / 8192 + FGX
	compute FY2, (x*FGB + y*FGD) / 8192 + FGY
  done:
end calminstruction

; the file named AV becomes font NFONT
calminstruction font_file
	local	name, a, n, o, i, t, c, g, k, segs, end_, adv, x0, y0, x1, y1, part, first, z
	arrange name, =fontname.NFONT
	publish name:, AV
	arrange FAREA, FFILE.NFONT
	gbout	=virtual =at 0
	gbout	FAREA::
	gbout	=file name
	gbasm	end virtual
	compute o, 0
	call	u32, o
	check	FV = 'fctt' bswap 4 | FV = 74746366h
	jno	single
	compute o, 12
	call	u32, o
	compute o, FV
 single:
	call	u32, o
	check	FV = 10000h | FV = 74727565h
	jyes	sfnt
	gboops	'gBASIC: this is not a TrueType font (fonts with PostScript outlines are not supported)'
 sfnt:	compute i, o + 4
	call	u16, i
	compute n, FV
	compute o, o + 12
	compute FGLYF, 0
 table: check	n > 0
	jno	tables
	call	u32, o
	compute t, FV
	compute i, o + 8
	call	u32, i
	check	t = 68656164h
	jno	not_0
	compute FHEAD, FV
 not_0:
	check	t = 68686561h
	jno	not_1
	compute FHHEA, FV
 not_1:
	check	t = 6C6F6361h
	jno	not_2
	compute FLOCA, FV
 not_2:
	check	t = 676C7966h
	jno	not_3
	compute FGLYF, FV
 not_3:
	check	t = 686D7478h
	jno	not_4
	compute FHMTX, FV
 not_4:
	check	t = 636D6170h
	jno	not_5
	compute FCMAP, FV
 not_5:
	compute o, o + 16
	compute n, n-1
	jump	table
 tables:
	check	FGLYF
	jyes	outlines
	gboops	'gBASIC: the font has no TrueType outlines'
 outlines:
	compute o, FHEAD + 50
	call	u16, o
	compute FLONG, FV
	compute o, FHHEA + 34
	call	u16, o
	compute FNHM, FV
	; a Unicode mapping of format 4
	compute o, FCMAP + 2
	call	u16, o
	compute n, FV
	compute o, FCMAP + 4
	compute c, 0
 map:	check	n > 0
	jno	maps
	compute i, o + 4
	call	u32, i
	compute i, FCMAP + FV
	call	u16, i
	check	FV = 4
	jno	mnext
	compute c, i
 mnext: compute o, o + 8
	compute n, n-1
	jump	map
 maps:	check	c
	jyes	mapped
	gboops	'gBASIC: the font has no character map of format 4'
 mapped:
	compute o, c + 6
	call	u16, o
	compute segs, FV

	arrange t, FTABLE.NFONT
	gbout	=virtual =at 0
	gbout	t::
	emit	4, 7
	compute o, FHEAD + 18
	call	u16, o
	emit	4, 2*FV
	compute o, FHHEA + 4
	call	s16, o
	emit	4, 2*FV
	compute o, FHHEA + 6
	call	s16, o
	emit	4, (-2*FV)
	compute o, FHHEA + 8
	call	s16, o
	emit	4, 2*FV
	emit	12, 0
	gbasm	end virtual

	; every character: its glyph, then the curves of it
	arrange z, FCURVE.NFONT
	gbout	=virtual =at 0
	gbout	z::
	gbasm	end virtual
	compute k, 0
	compute i, 32
	compute first, NCURVE
 char:	check	i < 384
	jno	ready
	compute g, 0
 seg:	check	k < segs
	jno	have
	compute o, c + 14 + k
	call	u16, o
	compute end_, FV
	check	end_ < i
	jno	inside
	compute k, k+2
	jump	seg
 inside:
	compute o, c + 16 + segs + k
	call	u16, o
	check	FV <= i
	jno	have
	compute a, FV
	compute o, c + 16 + 2*segs + k
	call	s16, o
	compute g, FV
	compute o, c + 16 + 3*segs + k
	call	u16, o
	check	FV
	jyes	indirect
	compute g, (g + i) and 0FFFFh
	jump	have
 indirect:
	compute o, o + FV + 2*(i - a)
	call	u16, o
	check	FV
	jno	have
	compute g, (g + FV) and 0FFFFh
 have:	compute o, g
	check	o < FNHM
	jyes	metric
	compute o, FNHM - 1
 metric:
	compute o, FHMTX + 4*o
	call	u16, o
	compute adv, FV
	; bounds, from the glyph's header
	compute x0, 0
	compute y0, 0
	compute x1, 0
	compute y1, 0
	check	FLONG
	jyes	long
	compute o, FLOCA + g*2
	call	u16, o
	compute a, FV*2
	compute o, o+2
	call	u16, o
	compute n, FV*2
	jump	found
 long:	compute o, FLOCA + g*4
	call	u32, o
	compute a, FV
	compute o, o+4
	call	u32, o
	compute n, FV
 found: check	a = n
	jyes	empty
	compute o, FGLYF + a + 2
	call	s16, o
	compute x0, FV
	compute o, o+2
	call	s16, o
	compute y1, -FV
	compute o, o+2
	call	s16, o
	compute x1, FV
	compute o, o+2
	call	s16, o
	compute y0, -FV
 empty: compute FCOUNT, 0
	gbout	=virtual z
	compute FGID, g
	compute FGA, 16384
	compute FGB, 0
	compute FGC, 0
	compute FGD, 16384
	compute FGX, 0
	compute FGY, 0
	call	font_outline
 parts: take	FGD, FPART
	jno	whole
	take	FGC, FPART
	take	FGB, FPART
	take	FGA, FPART
	take	FGY, FPART
	take	FGX, FPART
	take	FGID, FPART
	call	font_outline
	jump	parts
 whole: gbasm	end virtual
	gbout	=virtual t
	emit	4, first
	emit	2, FCOUNT
	emit	2, 2*adv
	emit	2, (2*x0) and 0FFFFh
	emit	2, (2*y0) and 0FFFFh
	emit	2, (2*x1) and 0FFFFh
	emit	2, (2*y1) and 0FFFFh
	gbasm	end virtual
	compute first, first + 2*FCOUNT
	compute i, i+1
	jump	char
 ready: arrange a, FSIZE.NFONT
	compute n, first - NCURVE
	publish a:, n
	compute NCURVE, first
end calminstruction

; the built-in font: its table and its curves are in one file
virtual at 0
	fonts_builtin::
	file 'fonts/builtin.bin'
	?FONT0 = ($ - 32 - 352*16) / 8
end virtual
?NCURVE = FONT0

; all fonts together, once the program has been read
calminstruction font_blob
	local	a, n, i, d, size
	gbout	=virtual =at 0
	arrange a, BLOBAREA.FONTBLOB
	gbout	a::
	emit	4, NFONT
	emit	4, 16 + NFONT*(32 + 352*16)
	emit	4, NCURVE
	emit	4, 0
	compute n, 32 + 352*16
	load	d, fonts_builtin:0, n
	emit	n, d
	compute i, 1
  each: check	i < NFONT
	jno	curves
	arrange a, FTABLE.i
	load	d, a:0, n
	emit	n, d
	compute i, i+1
	jump	each
curves: compute n, FONT0*8
	load	d, fonts_builtin:32+352*16, n
	emit	n, d
	compute i, 1
 curve: check	i < NFONT
	jno	done
	arrange a, FSIZE.i
	compute n, a*8
	arrange a, FCURVE.i
	check	n
	jno	cnext
	load	d, a:0, n
	emit	n, d
 cnext: compute i, i+1
	jump	curve
  done: arrange a, BLOB.FONTBLOB.=size
	compute n, 16 + NFONT*(32 + 352*16) + NCURVE*8
	publish a, n
	gbasm	end virtual
end calminstruction

macro addon_ready
	BASIC.addon_ready
	if BASIC.FONTBLOB >= 0
		BASIC.font_blob
	end if
end macro

restore FPART				; a stack, it was only there to be bound
