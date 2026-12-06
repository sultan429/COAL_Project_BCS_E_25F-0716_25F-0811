;=====================================================================
;  SUPER MARIO ENGINE - COAL Semester Project          file: MARIO.ASM
;  Build: nasm -f bin mario.asm -o MARIO.COM     Run in DOSBox: MARIO
;
;  Procedures get their inputs on the stack: the caller PUSHes them in
;  the order of the header, the procedure reads them with BP (the last
;  one pushed is at [bp+4]) and removes them with "ret N".
;  Every procedure keeps all registers (PUSHA/POPA or PUSH/POP), except
;  AX when the header says it returns a value in AX.
;=====================================================================
org 100h
jmp start

;============================ CONSTANTS ==============================
LEVEL_W      equ 60             ; level width in tiles (60 x 12 tiles)
LEVEL_PIXELS equ 960            ; 60 * 16
MAP_SIZE     equ 720            ; 60 * 12
CAMERA_MAX   equ 640            ; 960 - 320
POLE_X       equ 903            ; x of the flag pole (column 56)
T_SKY        equ 0              ; tile numbers (1 to 10 are solid)
T_GROUND     equ 1
T_BRICK      equ 2
T_QCOIN      equ 3              ; "?" block with a coin
T_QMUSH      equ 4              ; "?" block with a mushroom
T_EMPTY      equ 5
T_COIN       equ 11
T_POLE       equ 12
BLACK        equ 0              ; colours of our palette
WHITE        equ 1
RED          equ 3
YELLOW       equ 10
GOLD         equ 11
SKY          equ 16
PANEL        equ 17
KEY_ESC      equ 01h            ; keyboard scan codes
KEY_ENTER    equ 1Ch
KEY_UP       equ 48h
KEY_DOWN     equ 50h
KEY_LEFT     equ 4Bh
KEY_RIGHT    equ 4Dh
KEY_SPACE    equ 39h
KEY_SHIFT    equ 2Ah
KEY_P        equ 19h
KEY_T        equ 14h            ; debug: time = 5
KEY_C        equ 2Eh            ; debug: coins = 99

; Physics in 8.8 fixed point (high byte = pixels, low byte = 1/256).
; The timer gives 18.2 frames a second, so the 30 fps values of the
; manual are scaled: speeds x 1.65, accelerations x 2.72.
WALK_ACC     equ 0057h          ; 0.34
FRICTION     equ 002Bh          ; 0.17
BRAKE        equ 00AEh          ; 0.68
MAX_WALK     equ 0279h          ; 2.47  (1.5 at 30 fps)
MAX_RUN      equ 041Fh          ; 4.12  (2.5 at 30 fps)
GRAVITY      equ 00AEh          ; 0.68  (0.25 at 30 fps)
JUMP_SPEED   equ 0F6F0h         ; -9.06 (-5.5 at 30 fps)
JUMP_CUT     equ 0FCB4h         ; -3.30 (-2.0 at 30 fps)
MAX_FALL     equ 0697h          ; 6.59  (4.0 at 30 fps)
BOUNCE       equ 0FB0Fh         ; -4.94 (-3.0 at 30 fps)
DEATH_HOP    equ 0F82Ch         ; -7.83 (about 48 px up)
GOOMBA_SPEED equ 00D3h          ; 0.82  (0.5 at 30 fps)
KOOPA_SPEED  equ 013Ch          ; 1.24  (0.75 at 30 fps)
SHELL_SPEED  equ 04F1h          ; 4.94  (3.0 at 30 fps)
MUSH_SPEED   equ 01A6h          ; 1.65  (1.0 at 30 fps)
INVULN_TICKS equ 36             ; times in ticks (18.2 = 1 second)
FLAT_TICKS   equ 18
GRACE_TICKS  equ 5
DYING_TICKS  equ 32
LOST_TICKS   equ 36
HIDE_TICKS   equ 18
S_TITLE      equ 0              ; game states (index of state_table)
S_PLAY       equ 1
S_PAUSE      equ 2
S_DYING      equ 3
S_LOST       equ 4
S_WIN        equ 5
S_DONE       equ 6
S_OVER       equ 7
S_EXIT       equ 8
E_TYPE       equ 0              ; one enemy / mushroom record = 16 bytes
E_STATE      equ 1
E_XF         equ 2              ; x fraction (byte), then x pixels (word)
E_X          equ 3
E_YF         equ 5              ; y fraction (byte), then y pixels (word)
E_Y          equ 6
E_SPEED      equ 8              ; 8.8 speed (word)
E_DIR        equ 10             ; 0 left, 1 right
E_TIMER      equ 11
E_VY         equ 12             ; 8.8 falling speed (word)
E_SIZE       equ 16
GOOMBA       equ 1              ; types
KOOPA        equ 2
MUSHROOM     equ 3
WAITING      equ 0              ; states
WALKING      equ 1
FLAT         equ 2
SHELL        equ 3
SLIDING      equ 4
MIRROR       equ 1              ; DrawSprite flags
TALL         equ 2              ; 16 x 32 picture
WORLD        equ 4              ; x is a level position (minus camera)

;======================== START AND MAIN LOOP ========================
start:
    mov ax, cs                  ; frame buffer = the 64 KB segment just
    add ax, 1000h               ; above our program (DOS gives a .COM
    mov [buffer_seg], ax        ; program all free memory)
    mov ax, 0013h               ; video mode 13h: 320 x 200, 256 colours
    int 10h
    call SetPalette
    call InstallInterrupts
    call ResetMap               ; the title shows the level
main_loop:
    call WaitForTick            ; one frame per timer tick
    mov bx, [state]
    shl bx, 1
    call [state_table + bx]     ; jump table of the game states
    cmp word [state], S_EXIT
    je exit_program
    call CopyBuffer             ; show the finished picture
    jmp main_loop
exit_program:
    call RemoveInterrupts       ; give keyboard and timer back
    mov ax, 0003h               ; text mode
    int 10h
    mov ax, 4C00h               ; back to DOS
    int 21h

;============================== DRAWING ==============================
; All drawing goes into the frame buffer. Pixel (x, y) is at y*320 + x,
; and y*320 = y*256 + y*64 (two shifts and an add).

; SetPalette: our colours to the VGA (port 3C8h = first colour,
; port 3C9h = red, green, blue of each colour)
SetPalette:
    pusha
    mov dx, 3C8h
    mov al, 0
    out dx, al
    inc dx
    mov si, palette
    mov cx, 18*3
.next:
    mov al, [si]
    out dx, al
    inc si
    loop .next
    popa
    ret

; ClearBuffer(colour): fill the frame buffer with REP STOSW
ClearBuffer:
    push bp
    mov bp, sp
    pusha
    push es
    mov es, [buffer_seg]
    mov di, 0
    mov al, [bp+4]
    mov ah, al                  ; 2 pixels per word
    mov cx, 32000
    cld
    rep stosw
    pop es
    popa
    pop bp
    ret 2

; CopyBuffer: frame buffer -> video memory A000h with REP MOVSW
CopyBuffer:
    pusha
    push ds
    push es
    mov ax, 0A000h
    mov es, ax
    mov di, 0
    mov ds, [buffer_seg]
    mov si, 0
    mov cx, 32000
    cld
    rep movsw
    pop es
    pop ds
    popa
    ret

; FillRect(x, y, width, height, colour): rectangle fully on screen
FillRect:
    push bp
    mov bp, sp
    pusha
    push es
    mov es, [buffer_seg]
    mov bx, [bp+10]             ; DI = y*320 + x
    mov di, bx
    shl di, 8
    shl bx, 6
    add di, bx
    add di, [bp+12]
    mov al, [bp+4]
    mov dx, [bp+6]              ; rows
    cld
.row:
    mov cx, [bp+8]              ; one row with REP STOSB
    push di
    rep stosb
    pop di
    add di, 320
    dec dx
    jnz .row
    pop es
    popa
    pop bp
    ret 10

; DrawBox(x, y, width, height): gold box with a blue inside
DrawBox:
    push bp
    mov bp, sp
    pusha
    push word [bp+10]
    push word [bp+8]
    push word [bp+6]
    push word [bp+4]
    push word GOLD
    call FillRect
    mov ax, [bp+10]
    add ax, 3
    push ax
    mov ax, [bp+8]
    add ax, 3
    push ax
    mov ax, [bp+6]
    sub ax, 6
    push ax
    mov ax, [bp+4]
    sub ax, 6
    push ax
    push word PANEL
    call FillRect
    popa
    pop bp
    ret 8

; PutPixel(x, y, colour): one pixel at y*320 + x (skipped if off screen)
PutPixel:
    push bp
    mov bp, sp
    pusha
    push es
    mov ax, [bp+8]              ; x
    mov bx, [bp+6]              ; y
    cmp ax, 0
    jl .done
    cmp ax, 320
    jge .done
    cmp bx, 0
    jl .done
    cmp bx, 200
    jge .done
    mov di, bx                  ; DI = y*256 + y*64 + x
    shl di, 8
    shl bx, 6
    add di, bx
    add di, ax
    mov es, [buffer_seg]
    mov al, [bp+4]
    mov [es:di], al
.done:
    pop es
    popa
    pop bp
    ret 6

; DrawChar(x, y, char, colour, size): our font has 8 bytes per
; character, 1 bit = 1 pixel. size 2 = double size.
DrawChar:
    push bp
    mov bp, sp
    pusha
    mov ax, [bp+8]
    cmp ax, 43                  ; font has characters 43 (+) to 90 (Z);
    jl .done                    ; a space just leaves a gap
    cmp ax, 90
    jg .done
    sub ax, 43
    shl ax, 3                   ; 8 bytes per character
    mov si, font
    add si, ax
    mov dx, [bp+10]             ; DX = y
    mov ch, 8                   ; 8 rows
.row:
    mov bl, [si]
    mov ax, [bp+12]             ; AX = x
    mov cl, 8                   ; 8 columns
.column:
    test bl, 80h                ; left bit set: draw a size x size square
    jz .noPixel
    push ax
    push dx
    push word [bp+4]
    push word [bp+4]
    push word [bp+6]
    call FillRect
.noPixel:
    shl bl, 1
    add ax, [bp+4]
    dec cl
    jnz .column
    inc si
    add dx, [bp+4]
    dec ch
    jnz .row
.done:
    popa
    pop bp
    ret 10

; DrawText(x, y, address, colour, size): text ending with 0
DrawText:
    push bp
    mov bp, sp
    pusha
    mov si, [bp+8]
    mov ax, [bp+12]
    mov dx, [bp+4]
    shl dx, 3                   ; DX = width of a character
.next:
    mov bl, [si]
    cmp bl, 0
    je .done
    mov bh, 0
    push ax
    push word [bp+10]
    push bx
    push word [bp+6]
    push word [bp+4]
    call DrawChar
    add ax, dx
    inc si
    jmp .next
.done:
    popa
    pop bp
    ret 10

; DrawTexts(address): draws a list of texts. Each line of the list is
; x, y, text, colour, size (5 words). The list ends with -1.
DrawTexts:
    push bp
    mov bp, sp
    pusha
    mov si, [bp+4]
.next:
    cmp word [si], -1
    je .done
    push word [si]
    push word [si+2]
    push word [si+4]
    push word [si+6]
    push word [si+8]
    call DrawText
    add si, 10
    jmp .next
.done:
    popa
    pop bp
    ret 2

; PrintNumber(x, y, number, digits, colour): divide by 10 again and
; again, PUSH each remainder (a digit), then POP them in the right order
PrintNumber:
    push bp
    mov bp, sp
    pusha
    mov ax, [bp+8]
    mov bx, 10
    mov cx, [bp+6]
.divide:
    mov dx, 0
    div bx                      ; AX = AX / 10, DX = digit
    push dx
    loop .divide
    mov cx, [bp+6]
    mov bx, [bp+12]
.print:
    pop dx
    add dx, '0'
    push bx
    push word [bp+10]
    push dx
    push word [bp+4]
    push word 1
    call DrawChar
    add bx, 8
    loop .print
    popa
    pop bp
    ret 10

; MoveCamera: follow Mario when he is past x 160 on the screen, never
; more than 640, never back. Mario cannot go left of the screen.
MoveCamera:
    pusha
    mov ax, [mario_x]
    sub ax, [camera_x]
    cmp ax, 160
    jle .leftWall
    mov ax, [mario_x]
    sub ax, 160
    cmp ax, CAMERA_MAX
    jle .notTooFar
    mov ax, CAMERA_MAX
.notTooFar:
    cmp ax, [camera_x]
    jle .leftWall
    mov [camera_x], ax
.leftWall:
    mov ax, [camera_x]
    cmp [mario_x], ax
    jge .done
    mov [mario_x], ax
    mov byte [mario_xf], 0
    mov word [mario_vx], 0
.done:
    popa
    ret

;===================== FIXED POINT AND RECTANGLES ====================
; AddSpeed(address, speed): position += speed. Position = fraction byte +
; pixel word. Speed is 8.8 (AH pixels, AL fraction): ADD the fractions,
; then ADC AH (made a signed word DX, DH = FFh if negative) + carry.
AddSpeed:
    push bp
    mov bp, sp
    pusha
    mov bx, [bp+6]
    mov ax, [bp+4]
    mov dl, ah
    mov dh, 0
    cmp ah, 0
    jge .positive
    mov dh, 0FFh
.positive:
    add [bx], al
    adc [bx+1], dx
    popa
    pop bp
    ret 4

; Overlap(x1, y1, h1, x2, y2, h2) -> AX = 1 if two boxes 16 wide touch.
; (2 px are left out on each side.) Touch when x1 < x2+12, x2 < x1+12,
; y1 < y2+h2 and y2 < y1+h1.
Overlap:
    push bp
    mov bp, sp
    push bx
    mov ax, 0
    mov bx, [bp+8]
    add bx, 12
    cmp [bp+14], bx
    jge .done
    mov bx, [bp+14]
    add bx, 12
    cmp [bp+8], bx
    jge .done
    mov bx, [bp+6]
    add bx, [bp+4]
    cmp [bp+12], bx
    jge .done
    mov bx, [bp+12]
    add bx, [bp+10]
    cmp [bp+6], bx
    jge .done
    mov ax, 1
.done:
    pop bx
    pop bp
    ret 12
;=============================== MARIO ===============================
; mario_x, mario_y = top-left corner. mario_h = 16 (Small) or 32 (Super).

; MoveMario: keys -> speed, jump, gravity, then move X and fix walls,
; then move Y and fix floor / ceiling, then check for a pit
MoveMario:
    pusha
    mov ax, [mario_y]
    mov [mario_old_y], ax       ; for the stomp test
    mov bx, MAX_WALK            ; BX = speed limit
    cmp byte [keys+KEY_SHIFT], 1
    jne .limitSet
    mov bx, MAX_RUN
.limitSet:
    mov ax, [mario_vx]
    cmp byte [keys+KEY_RIGHT], 1
    jne .notRight
    cmp byte [keys+KEY_LEFT], 1
    je .noKey                   ; both keys = no key
    mov byte [facing], 0
    add ax, WALK_ACC
    cmp word [mario_vx], 0
    jge .limitRight
    add ax, BRAKE-WALK_ACC      ; was going left: brake harder
.limitRight:
    cmp ax, bx
    jle .saveSpeed
    mov ax, bx
    jmp .saveSpeed
.notRight:
    cmp byte [keys+KEY_LEFT], 1
    jne .noKey
    mov byte [facing], 1
    sub ax, WALK_ACC
    cmp word [mario_vx], 0
    jle .limitLeft
    sub ax, BRAKE-WALK_ACC      ; was going right: brake harder
.limitLeft:
    neg bx
    cmp ax, bx
    jge .saveSpeed
    mov ax, bx
    jmp .saveSpeed
.noKey:                         ; friction slows him down to 0
    cmp ax, 0
    je .saveSpeed
    jl .slowLeft
    sub ax, FRICTION
    jge .saveSpeed
    mov ax, 0
    jmp .saveSpeed
.slowLeft:
    add ax, FRICTION
    jle .saveSpeed
    mov ax, 0
.saveSpeed:
    mov [mario_vx], ax
    cmp byte [keys+KEY_SPACE], 1    ;---- jump
    je .spaceDown
    mov byte [space_used], 0    ; Space let go: next press may jump
    cmp word [mario_vy], JUMP_CUT
    jge .jumpDone
    mov word [mario_vy], JUMP_CUT   ; let go while rising: short jump
    jmp .jumpDone
.spaceDown:
    cmp byte [on_ground], 1     ; only from the ground, once per press
    jne .jumpDone
    cmp byte [space_used], 1
    je .jumpDone
    mov word [mario_vy], JUMP_SPEED
    mov byte [on_ground], 0
    mov byte [space_used], 1
.jumpDone:
    mov ax, [mario_vy]          ;---- gravity
    add ax, GRAVITY
    cmp ax, MAX_FALL
    jle .fallOk
    mov ax, MAX_FALL
.fallOk:
    mov [mario_vy], ax
    push word mario_xf          ;---- move X, then walls
    push word [mario_vx]
    call AddSpeed
    mov cx, [mario_x]           ; CX = side in front of him
    cmp word [mario_vx], 0
    je .xDone
    jl .testWall
    add cx, 15
.testWall:
    push cx
    call WallAt
    cmp ax, 1
    jne .xDone
    and cx, 0FFF0h              ; x of the wall tile
    add cx, 16                  ; going left: stand right of it
    cmp word [mario_vx], 0
    jl .placeX
    sub cx, 32                  ; going right: stand left of it
.placeX:
    mov [mario_x], cx
    mov byte [mario_xf], 0
    mov word [mario_vx], 0
.xDone:
    push word mario_yf          ;---- move Y, then floor / ceiling
    push word [mario_vy]
    call AddSpeed
    cmp word [mario_vy], 0
    jl .goingUp
    mov dx, [mario_y]           ; falling: pixel under the feet
    add dx, [mario_h]
    push word [mario_x]
    push dx
    call IsSolid
    mov bx, ax
    mov cx, [mario_x]
    add cx, 15
    push cx
    push dx
    call IsSolid
    or ax, bx
    mov [on_ground], al
    cmp ax, 1
    jne .yDone
    and dx, 0FFF0h              ; land on top of the tile
    sub dx, [mario_h]
    mov [mario_y], dx
    mov byte [mario_yf], 0
    mov word [mario_vy], 0
    mov word [stomp_chain], 0
    jmp .yDone
.goingUp:                       ; rising: test middle, left, right of head
    mov byte [on_ground], 0
    mov dx, [mario_y]
    mov cx, [mario_x]
    add cx, 8
    push cx
    push dx
    call IsSolid
    cmp ax, 1
    je .hitHead
    sub cx, 8
    push cx
    push dx
    call IsSolid
    cmp ax, 1
    je .hitHead
    add cx, 15
    push cx
    push dx
    call IsSolid
    cmp ax, 1
    jne .yDone
.hitHead:
    push cx                     ; the block reacts
    push dx
    call HitBlock
    and dx, 0FFF0h              ; Mario just under the block, falling
    add dx, 16
    mov [mario_y], dx
    mov byte [mario_yf], 0
    mov word [mario_vy], 0
.yDone:
    cmp word [mario_y], 192     ; fell into a pit?
    jl .done
    mov byte [dead], 2          ; 2 = pit (no hop)
.done:
    popa
    ret

; WallAt(x) -> AX = 1 if a solid tile is at column x beside Mario's
; body (top, top+15 and bottom are tested)
WallAt:
    push bp
    mov bp, sp
    push bx
    mov bx, [mario_y]
    push word [bp+4]
    push bx
    call IsSolid
    cmp ax, 1
    je .done
    add bx, 15
    push word [bp+4]
    push bx
    call IsSolid
    cmp ax, 1
    je .done
    mov bx, [mario_y]
    add bx, [mario_h]
    dec bx
    push word [bp+4]
    push bx
    call IsSolid
.done:
    pop bx
    pop bp
    ret 2

; DrawMario: stand / run / jump picture, Small or Super.
; While blinking he is drawn only every other 2 ticks.
DrawMario:
    pusha
    cmp byte [mario_visible], 1
    jne .done
    cmp word [invuln], 0
    je .draw
    test word [ticks], 2
    jnz .done
.draw:
    mov si, 0                   ; SI = 0 stand, 2 run, 4 jump
    cmp byte [on_ground], 1
    je .onGround
    mov si, 4
    jmp .picked
.onGround:
    cmp word [mario_vx], 0
    je .picked
    mov si, 2
.picked:
    mov al, [facing]            ; flags: MIRROR if facing left
    mov ah, 0
    or ax, WORLD
    mov bx, [small_pictures+si]
    cmp byte [hp], 2
    jne .show
    mov bx, [super_pictures+si]
    or ax, TALL
.show:
    push word [mario_x]
    push word [mario_y]
    push bx
    push ax
    call DrawSprite
.done:
    popa
    ret

;============================== ENEMIES ==============================
; 8 records of 16 bytes; BX points to one, fields are [bx+E_X] etc.

; WalkForward(record) -> AX = 1 if it turned: move left or right; at a
; wall go back to the old place and turn around (also for the mushroom)
WalkForward:
    push bp
    mov bp, sp
    push bx
    push cx
    push dx
    push si
    mov bx, [bp+4]
    mov dl, [bx+E_XF]           ; old x in DL and CX
    mov cx, [bx+E_X]
    mov ax, [bx+E_SPEED]
    cmp byte [bx+E_DIR], 1
    je .move
    neg ax                      ; going left
.move:
    lea si, [bx+E_XF]
    push si
    push ax
    call AddSpeed
    mov ax, [bx+E_X]            ; front edge
    cmp byte [bx+E_DIR], 1
    jne .test
    add ax, 15
.test:
    push ax
    mov ax, [bx+E_Y]
    add ax, 8
    push ax
    call IsSolid
    cmp ax, 1
    jne .done
    mov [bx+E_XF], dl           ; wall: back, and turn around
    mov [bx+E_X], cx
    xor byte [bx+E_DIR], 1
.done:
    pop si
    pop dx
    pop cx
    pop bx
    pop bp
    ret 2

; Fall(record): gravity, then land on a solid tile
Fall:
    push bp
    mov bp, sp
    pusha
    mov bx, [bp+4]
    mov ax, [bx+E_VY]
    add ax, GRAVITY
    cmp ax, MAX_FALL
    jle .speedOk
    mov ax, MAX_FALL
.speedOk:
    mov [bx+E_VY], ax
    lea cx, [bx+E_YF]
    push cx
    push ax
    call AddSpeed
    mov dx, [bx+E_Y]            ; pixel under the feet
    add dx, 16
    push word [bx+E_X]
    push dx
    call IsSolid
    mov si, ax
    mov cx, [bx+E_X]
    add cx, 15
    push cx
    push dx
    call IsSolid
    or ax, si
    jz .done
    and dx, 0FFF0h              ; stand on the tile
    sub dx, 16
    mov [bx+E_Y], dx
    mov byte [bx+E_YF], 0
    mov word [bx+E_VY], 0
.done:
    popa
    pop bp
    ret 2

; AtLedge(record) -> AX = 1 if there is no floor under the front edge
AtLedge:
    push bp
    mov bp, sp
    push bx
    mov bx, [bp+4]
    mov ax, [bx+E_X]
    cmp byte [bx+E_DIR], 1
    jne .test
    add ax, 15
.test:
    push ax
    mov ax, [bx+E_Y]
    add ax, 16
    push ax
    call IsSolid
    xor ax, 1                   ; solid (1) -> 0, empty (0) -> 1
    pop bx
    pop bp
    ret 2

; Touches(record, all) -> AX = address of another enemy it touches, or 0.
; all = 0: only walking enemies and still shells (used for turning)
; all = 1: every enemy that is not squashed (used by a sliding shell)
Touches:
    push bp
    mov bp, sp
    push bx
    push cx
    push si
    mov bx, [bp+6]
    mov si, enemies
    mov cx, 8
.next:
    cmp si, bx
    je .skip
    cmp byte [si+E_TYPE], 0
    je .skip
    cmp byte [si+E_STATE], FLAT
    je .skip
    cmp word [bp+4], 1
    je .test
    cmp byte [si+E_STATE], SLIDING
    je .skip
.test:
    push word [bx+E_X]
    push word [bx+E_Y]
    push word 16
    push word [si+E_X]
    push word [si+E_Y]
    push word 16
    call Overlap
    cmp ax, 1
    jne .skip
    mov ax, si
    jmp .done
.skip:
    add si, E_SIZE
    loop .next
    mov ax, 0
.done:
    pop si
    pop cx
    pop bx
    pop bp
    ret 4

; MoveEnemies: one step for every enemy
MoveEnemies:
    pusha
    mov bx, enemies
    mov cx, 8
.next:
    cmp byte [bx+E_TYPE], 0
    je near .skip               ; (near: the label is far away)
    cmp word [bx+E_Y], 200      ; in a pit: removed
    jge near .remove            ; (near: the label is far away)
    mov ax, [camera_x]          ; far left of the camera: removed
    sub ax, 48
    cmp [bx+E_X], ax
    jl near .remove             ; (near: the label is far away)
    mov al, [bx+E_STATE]
    cmp al, WALKING
    je .walking
    cmp al, SLIDING
    je .sliding
    cmp al, SHELL
    je .fall                    ; a still shell only falls
    cmp al, FLAT
    je .flat
    mov ax, [camera_x]          ; WAITING: start one tile from the screen
    add ax, 336
    cmp [bx+E_X], ax
    jge .skip
    mov byte [bx+E_STATE], WALKING
    jmp .skip
.flat:
    dec byte [bx+E_TIMER]       ; squashed Goomba disappears
    jnz .skip
    jmp .remove
.walking:
    mov dl, [bx+E_XF]           ; old x in DL and SI, old direction in DH
    mov si, [bx+E_X]
    mov dh, [bx+E_DIR]
    push bx
    call WalkForward            ; turns at walls by itself
    cmp ax, 1
    je .fall
    push bx                     ; another enemy in the way?
    push word 0
    call Touches
    cmp ax, 0
    jne .turnBack
    cmp byte [bx+E_TYPE], KOOPA ; a Koopa also turns at a ledge
    jne .fall
    push bx
    call AtLedge
    cmp ax, 1
    jne .fall
.turnBack:
    mov [bx+E_XF], dl
    mov [bx+E_X], si
    xor byte [bx+E_DIR], 1
    jmp .fall
.sliding:
    cmp byte [bx+E_TIMER], 0    ; grace time after the kick
    je .slide
    dec byte [bx+E_TIMER]
.slide:
    push bx
    call WalkForward            ; bounces off walls
    push bx
    push word 1
    call Touches                ; hits an enemy: it is removed, +500
    cmp ax, 0
    je .fall
    mov si, ax
    mov byte [si+E_TYPE], 0
    push word 500
    call AddScore
.fall:
    push bx
    call Fall
    jmp .skip
.remove:
    mov byte [bx+E_TYPE], 0
.skip:
    add bx, E_SIZE
    dec cx                      ; (LOOP cannot jump this far)
    jnz .next
    popa
    ret

; DrawEnemies: the right picture for every enemy
DrawEnemies:
    pusha
    mov bx, enemies
    mov cx, 8
.next:
    cmp byte [bx+E_TYPE], 0
    je .skip
    mov dx, WORLD               ; DX = flags
    cmp byte [bx+E_TYPE], KOOPA
    je .koopa
    mov ax, goomba_flat_pic
    cmp byte [bx+E_STATE], FLAT
    je .draw
    mov ax, goomba_pic
    test word [ticks], 4        ; flip every 4 ticks = walking
    jz .draw
    or dx, MIRROR
    jmp .draw
.koopa:
    mov ax, shell_pic
    cmp byte [bx+E_STATE], SHELL
    jge .draw                   ; SHELL or SLIDING
    mov ax, koopa_pic
    cmp byte [bx+E_DIR], 1
    je .draw
    or dx, MIRROR               ; walking left
.draw:
    push word [bx+E_X]
    push word [bx+E_Y]
    push ax
    push dx
    call DrawSprite
.skip:
    add bx, E_SIZE
    loop .next
    popa
    ret

; CountTime: 18.2 ticks = 1 second, so every tick adds 10 parts and
; every 182 parts the clock goes down 1. At 0 Mario dies.
; Also counts down the blinking time.
CountTime:
    pusha
    mov ax, [elapsed]
    mov bx, 10
    mul bx
    add [time_parts], ax
.second:
    cmp word [time_parts], 182
    jl .blink
    sub word [time_parts], 182
    cmp word [time_left], 0
    je .second
    dec word [time_left]
    jnz .second
    mov byte [dead], 1          ; time is up
    jmp .second
.blink:
    cmp word [invuln], 0
    je .done
    dec word [invuln]
.done:
    popa
    ret

;===================== NEW GAME, DYING, WINNING ======================
; ChangeState(state): switch the state and forget any old key press
ChangeState:
    push bp
    mov bp, sp
    push ax
    mov ax, [bp+4]
    mov [state], ax
    mov byte [last_key], 0
    pop ax
    pop bp
    ret 2

; NewGame: score, coins and lives back to the start, then the level
NewGame:
    mov word [score_low], 0
    mov word [score_high], 0
    mov word [coins], 0
    mov word [lives], 3
    call ResetLevel
    ret

; ResetLevel: start of a life - map, enemies, mushroom, clock, camera
; and Mario go back to the start
ResetLevel:
    pusha
    push es
    call ResetMap
    push ds
    pop es
    mov si, enemy_start         ; enemy start table -> enemies
    mov di, enemies
    mov cx, 8*E_SIZE/2
    cld
    rep movsw
    mov di, mario_xf            ; all Mario variables = 0 (REP STOSB)
    mov cx, mario_end - mario_xf
    mov al, 0
    rep stosb
    mov byte [mush+E_TYPE], 0
    mov word [mario_x], 32
    mov word [mario_y], 144
    mov word [mario_h], 16
    mov byte [hp], 1
    mov byte [on_ground], 1
    mov byte [space_used], 1
    mov byte [mario_visible], 1
    mov word [time_left], 300
    mov word [time_parts], 0
    mov word [camera_x], 0
    mov word [coin_timer], 0
    pop es
    popa
    ret

; StartDying: freeze the game, jump picture, hop (no hop in a pit)
StartDying:
    mov word [mario_vx], 0
    mov word [invuln], 0
    mov byte [on_ground], 0
    cmp byte [dead], 2
    je .pit
    mov word [mario_vy], DEATH_HOP
.pit:
    mov word [timer], DYING_TICKS
    push word S_DYING
    call ChangeState
    ret

; DrawGame: the whole game picture
DrawGame:
    push word SKY
    call ClearBuffer
    call DrawMap
    call DrawItems
    call DrawEnemies
    call DrawMario
    push word 0                 ; black strip under the level
    push word 192
    push word 320
    push word 8
    push word BLACK
    call FillRect
    call DrawHUD
    ret

;================= STATES (called through state_table) ===============
; TITLE: Up / Down choose, Enter selects, Esc exits
StateTitle:
    pusha
    call GetKey
    cmp ax, KEY_UP
    jne .notUp
    mov word [menu], 0
.notUp:
    cmp ax, KEY_DOWN
    jne .notDown
    mov word [menu], 1
.notDown:
    cmp ax, KEY_ESC
    je .exit
    cmp ax, KEY_ENTER
    jne .draw
    cmp word [menu], 1
    je .exit
    call NewGame                ; START GAME
    push word S_PLAY
    call ChangeState
    jmp .draw
.exit:
    push word S_EXIT
    call ChangeState
.draw:
    mov word [camera_x], 0      ; the level behind the menu box
    push word SKY
    call ClearBuffer
    call DrawMap
    push word 0                 ; black strip under the level
    push word 192
    push word 320
    push word 8
    push word BLACK
    call FillRect
    push word 32
    push word 8
    push word 256
    push word 136
    call DrawBox
    mov ax, 60                  ; red bar behind the chosen line
    cmp word [menu], 0
    je .bar
    mov ax, 76
.bar:
    push word 100
    push ax
    push word 120
    push word 12
    push word RED
    call FillRect
    push word title_texts
    call DrawTexts
    popa
    ret

; PLAYING: one frame of the game
StatePlay:
    pusha
    call GetKey
    cmp ax, KEY_P
    jne .notPause
    push word S_PAUSE
    call ChangeState
.notPause:
    cmp ax, KEY_ESC
    jne .notEsc
    push word S_TITLE
    call ChangeState
.notEsc:
    cmp ax, KEY_T               ; debug: time = 5
    jne .notT
    mov word [time_left], 5
.notT:
    cmp ax, KEY_C               ; debug: coins = 99
    jne .notC
    mov word [coins], 99
.notC:
    cmp word [state], S_PLAY
    jne .draw
    call MoveMario
    call MoveEnemies
    call MoveMushroom
    call CheckMario
    call CountTime
    cmp byte [dead], 0
    je .alive
    call StartDying
    jmp .draw
.alive:
    cmp byte [flag_touched], 1
    jne .camera
    call StartWin
    jmp .draw
.camera:
    call MoveCamera
.draw:
    call DrawGame
    popa
    ret

; DYING: fall with gravity, no collisions; then lives - 1
StateDying:
    pusha
    mov ax, [mario_vy]
    add ax, GRAVITY
    cmp ax, MAX_FALL
    jle .speedOk
    mov ax, MAX_FALL
.speedOk:
    mov [mario_vy], ax
    push word mario_yf
    push ax
    call AddSpeed
    dec word [timer]
    jnz .draw
    dec word [lives]
    mov ax, S_OVER
    cmp word [lives], 0
    je .next
    mov ax, S_LOST
    mov word [timer], LOST_TICKS
.next:
    push ax
    call ChangeState
.draw:
    call DrawGame
    popa
    ret

; LIFE LOST: 2 seconds, then the level restarts
StateLost:
    dec word [timer]
    jnz .draw
    call ResetLevel
    push word S_PLAY
    call ChangeState
.draw:
    push word BLACK
    call ClearBuffer
    push word 80
    push word 56
    push word 160
    push word 88
    call DrawBox
    push word lost_texts
    call DrawTexts
    push word 132
    push word 90
    push word small_stand
    push word 0
    call DrawSprite
    push word 166
    push word 94
    push word [lives]
    push word 2
    push word WHITE
    call PrintNumber
    ret

; GAME OVER: final score. Enter = title
StateOver:
    pusha
    call GetKey
    cmp ax, KEY_ENTER
    jne .draw
    push word S_TITLE
    call ChangeState
.draw:
    push word BLACK
    call ClearBuffer
    push word 40
    push word 48
    push word 240
    push word 104
    call DrawBox
    push word over_texts
    call DrawTexts
    push word 200
    push word 98
    push word [score_low]
    push word [score_high]
    push word YELLOW
    call PrintScore
    popa
    ret
StateExit:                      ; never runs: the main loop stops first
    ret
;================================ DATA ================================
buffer_seg     dw 0             ; frame buffer segment
state          dw S_TITLE
menu           dw 0             ; 0 START GAME, 1 EXIT
timer          dw 0
state_table    dw StateTitle, StatePlay, StatePause, StateDying, StateLost
               dw StateWin, StateDone, StateOver, StateExit
score_low      dw 0             ; 32-bit score = score_high:score_low
score_high     dw 0
coins          dw 0
lives          dw 3
time_left      dw 300
time_parts     dw 0             ; 182 parts = 1 second
mario_xf       db 0             ; x = fraction byte + pixel word
mario_x        dw 0
mario_yf       db 0             ; y = fraction byte + pixel word
mario_y        dw 0
mario_vx       dw 0             ; 8.8 speeds
mario_vy       dw 0
mario_h        dw 0             ; 16 Small, 32 Super
mario_old_y    dw 0
on_ground      db 0
hp             db 0             ; 1 Small, 2 Super
facing         db 0             ; 0 right, 1 left
space_used     db 0             ; Space not let go since the last jump
invuln         dw 0             ; blinking ticks left
stomp_chain    dw 0
dead           db 0             ; 1 enemy / time, 2 pit
falling        db 0
flag_touched   db 0
mario_visible  db 0
mario_end:
camera_x       dw 0
small_pictures dw small_stand, small_run, small_jump
super_pictures dw super_stand, super_run, super_jump
palette  db 0,0,0, 63,63,63, 4,4,4, 54,10,6, 63,42,26, 34,18,4   ; 0-5
         db 8,14,48, 60,38,20, 38,16,4, 46,20,6, 63,52,8, 44,28,0 ; 6-B
         db 6,40,6, 30,58,22, 0,20,0, 38,22,10                    ; C-F
         db 23,37,63, 6,8,30                                      ; 16-17
txt_world  db "WORLD 1-1", 0
txt_title1 db "SUPER MARIO", 0
txt_title2 db "ENGINE", 0
txt_start  db "START GAME", 0
txt_exit   db "EXIT", 0
txt_team1  db "COAL PROJECT - BCS-3E", 0     ; section
txt_team2  db "ABDULLAH SULTAN  25F-0716", 0 ; team members and
txt_team3  db "MARYAM HASSAN    25F-0811", 0 ; roll numbers
txt_help   db "UP/DOWN + ENTER  ESC=EXIT", 0
txt_ready  db "GET READY", 0
txt_final  db "FINAL SCORE", 0
txt_enter  db "PRESS ENTER FOR TITLE", 0
txt_over   db "GAME OVER", 0
title_texts dw 72,18,txt_title1,RED,2, 70,16,txt_title1,YELLOW,2
            dw 112,36,txt_title2,WHITE,2, 120,62,txt_start,WHITE,1
            dw 144,78,txt_exit,WHITE,1, 48,94,txt_team1,YELLOW,1
            dw 48,105,txt_team2,WHITE,1, 48,116,txt_team3,WHITE,1
            dw 60,128,txt_help,GOLD,1, -1
lost_texts  dw 124,70,txt_world,WHITE,1, 156,94,txt_x,WHITE,1
            dw 120,120,txt_ready,YELLOW,1, -1
over_texts  dw 88,64,txt_over,RED,2, 64,98,txt_final,WHITE,1
            dw 76,126,txt_enter,GOLD,1, -1
enemies    times 8*E_SIZE db 0  ; enemies while playing

; ---- enemies at the start of a life (copied into "enemies") ----
%macro ENEMY 3                  ; type, x, speed: one 16-byte record
    db %1, WAITING, 0           ; type, state, x fraction
    dw %2                       ; x
    db 0                        ; y fraction
    dw 144, %3, 0, 0, 0         ; y, speed, direction+timer, vy, spare
%endmacro
enemy_start:
    ENEMY GOOMBA, 208, GOOMBA_SPEED     ; near the start
    ENEMY KOOPA,  288, KOOPA_SPEED      ; between the two pipes
    ENEMY GOOMBA, 576, GOOMBA_SPEED     ; two Goombas together
    ENEMY GOOMBA, 600, GOOMBA_SPEED
    ENEMY GOOMBA, 704, GOOMBA_SPEED     ; under the bricks
    ENEMY KOOPA,  784, KOOPA_SPEED      ; before the stairs
    times 2*E_SIZE db 0         ; 2 free places (8 enemies at most)
; ---- font: characters 43 (+) to 90 (Z), 8 bytes each, 1 bit = 1 pixel ----
font:
    db 0,10h,10h,7Ch,10h,10h,0,0, 0,0,0,0,0,0,0,0   ; + ,
    db 0,0,0,7Ch,0,0,0,0, 0,0,0,0,0,0,0,0   ; - .
    db 04h,04h,08h,10h,20h,40h,40h,0, 38h,44h,4Ch,54h,64h,44h,38h,0   ; / 0
    db 10h,30h,10h,10h,10h,10h,38h,0, 38h,44h,04h,08h,10h,20h,7Ch,0   ; 1 2
    db 7Ch,08h,10h,08h,04h,44h,38h,0, 08h,18h,28h,48h,7Ch,08h,08h,0   ; 3 4
    db 7Ch,40h,78h,04h,04h,44h,38h,0, 18h,20h,40h,78h,44h,44h,38h,0   ; 5 6
    db 7Ch,04h,08h,10h,20h,20h,20h,0, 38h,44h,44h,38h,44h,44h,38h,0   ; 7 8
    db 38h,44h,44h,3Ch,04h,08h,30h,0, 0,10h,0,0,0,10h,0,0   ; 9 :
    db 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0   ; ; <
    db 0,0,7Ch,0,7Ch,0,0,0, 20h,10h,08h,04h,08h,10h,20h,0   ; = >
    db 0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0   ; ? @
    db 38h,44h,44h,7Ch,44h,44h,44h,0, 78h,44h,44h,78h,44h,44h,78h,0   ; A B
    db 38h,44h,40h,40h,40h,44h,38h,0, 70h,48h,44h,44h,44h,48h,70h,0   ; C D
    db 7Ch,40h,40h,78h,40h,40h,7Ch,0, 7Ch,40h,40h,78h,40h,40h,40h,0   ; E F
    db 38h,44h,40h,5Ch,44h,44h,3Ch,0, 44h,44h,44h,7Ch,44h,44h,44h,0   ; G H
    db 38h,10h,10h,10h,10h,10h,38h,0, 1Ch,08h,08h,08h,08h,48h,30h,0   ; I J
    db 44h,48h,50h,60h,50h,48h,44h,0, 40h,40h,40h,40h,40h,40h,7Ch,0   ; K L
    db 44h,6Ch,54h,54h,44h,44h,44h,0, 44h,44h,64h,54h,4Ch,44h,44h,0   ; M N
    db 38h,44h,44h,44h,44h,44h,38h,0, 78h,44h,44h,78h,40h,40h,40h,0   ; O P
    db 38h,44h,44h,44h,54h,48h,34h,0, 78h,44h,44h,78h,50h,48h,44h,0   ; Q R
    db 3Ch,40h,40h,38h,04h,04h,78h,0, 7Ch,10h,10h,10h,10h,10h,10h,0   ; S T
    db 44h,44h,44h,44h,44h,44h,38h,0, 44h,44h,44h,44h,44h,28h,10h,0   ; U V
    db 44h,44h,44h,54h,54h,54h,28h,0, 44h,44h,28h,10h,28h,44h,44h,0   ; W X
    db 44h,44h,28h,10h,10h,10h,10h,0, 7Ch,04h,08h,10h,20h,40h,7Ch,0   ; Y Z

; ---- pictures: 16 pixels a row, one hex digit = one colour (palette 0-F),
; "0" = transparent, 4 rows a line. 16 rows (Super Mario 32). All face right.
small_stand:  ; small Mario standing
db "0000033333000000","0000333333333000","0000555442400000","0005454442444000"
db "0005455444244400","0005544442222000","0000044444440000","0000336333000000"
db "0003336336333000","0033336666333300","004436A66A634400","0044466666644400"
db "0044666666664400","0000666006660000","0005550000555000","0055550000555500"
small_run:  ; small Mario running
db "0000033333000000","0000333333333000","0000555442400000","0005454442444000"
db "0005455444244400","0005544442222000","0000044444440000","0000333363300000"
db "0044333366334400","044433366A634440","0440666666660550","0000666666666550"
db "0006666666666550","0055666000666500","0055500000000000","0005550000000000"
small_jump:  ; small Mario jumping
db "0000033333000444","0000333333333444","0000555442400333","0005454442444333"
db "0005455444244433","0005544442222330","0000044444443300","0033333633363000"
db "0333333363336005","4433333366666055","44406636A66A6655","0405666666666655"
db "0055566666666655","0555666666600000","0500666600000000","0000000000000000"
super_stand:  ; Super Mario standing (16x32)
db "0000000000000000","0000000000000000","0000033333000000","0003333333333000"
db "0003333333333330","0005555444240000","0054455444244400","0054455544424440"
db "0055444444222220","0000444444444400","0000044444444000","0000333633330000"
db "0003333633333000","0033333663333300","0333333666333330","03333366A66A3333"
db "0443336666663344","0444366666666444","0444666666666444","0044666666666440"
db "0006666666666600","0006666666666600","0006666606666600","0006666000666600"
db "0006666000666600","0006666000666600","0006666000666600","0000666000666000"
db "0005555000555500","0055555000555550","0555555000555555","0555555000555555"
super_run:  ; Super Mario running (16x32)
db "0000000000000000","0000000000000000","0000033333000000","0003333333333000"
db "0003333333333330","0005555444240000","0054455444244400","0054455544424440"
db "0055444444222220","0000444444444400","0000044444444000","0000333633330000"
db "0033333663333000","0333333666333344","43333366A66A3444","4433336666663440"
db "4403366666666000","0006666666666000","0066666666666600","0066666666666660"
db "0066666606666660","0666666000666660","0666660000066660","6666600000006666"
db "6666000000000666","6660000000000666","6660000000000666","5550000000000555"
db "5555000000000555","5555000000005555","0555000000005555","0000000000000000"
super_jump:  ; Super Mario jumping (16x32)
db "0000000000000044","0000033333000444","0003333333333444","0003333333333333"
db "0005555444240333","0054455444244333","0054455544424433","0055444444222233"
db "0000444444444330","0000044444444330","0033333633333300","0333333633333000"
db "3333333663330000","3333333666330000","43333366A66A0000","4433336666660000"
db "4400666666666000","0006666666666600","0006666666666660","0066666606666665"
db "0066666000666655","0666660000066555","0666600000005555","6666000000000550"
db "6660000000000000","5550000000000000","5555000000000000","0555000000000000"
db "0000000000000000","0000000000000000","0000000000000000","0000000000000000"
goomba_pic:  ; Goomba
db "0000005555000000","0000055555500000","0000555555550000","0005555555555000"
db "0052255555522500","0555122552215550","0555121551215550","5555111551115555"
db "5555555555555555","5555555555555555","0555544444455550","0000004444000000"
db "0000044444422000","0022244444222200","0222224442222220","0222222002222200"
goomba_flat_pic:  ; Goomba squashed
db "0000000000000000","0000000000000000","0000000000000000","0000000000000000"
db "0000000000000000","0000000000000000","0000000000000000","0000000000000000"
db "0000555555550000","0055112552115500","0555555555555550","5555555555555555"
db "0555444444445550","0222244444422220","2222220000222222","0000000000000000"
koopa_pic:  ; Koopa Troopa
db "0000000000000000","0000000000AAA000","000000000AAAAA00","000000000AA21A00"
db "000000000AA22A00","0000000000AAAAA0","00000DDDD0AAAA00","0000DEEDDD0AA000"
db "000DEEDDEED0AA00","00DDEEEEDDEDAA00","00DEEDDEEEED0A00","0111111111111100"
db "00DDDDDDDDDDDD00","000AAAA00AAAA000","00AAAAA00AAAAA00","0022220000222200"
shell_pic:  ; Koopa shell
db "0000000000000000","0000000000000000","0000000000000000","0000000000000000"
db "0000000000000000","000000DDDD000000","0000DDEEDDDD0000","000DEEDDDDEED000"
db "00DDEEDEEDEEDD00","00DEEEEDDEEEED00","0DDDEEDDDDEEDDD0","0DDEEDDEEDDEEDD0"
db "0111111111111110","00DDDDDDDDDDDD00","0001111111111000","0000111111110000"

; ---- not written yet: empty stubs, replaced in later commits ----
AddScore:         ret 2
CheckMario:       ret
DrawHUD:          ret
DrawItems:        ret
DrawMap:          ret
DrawSprite:       ret 8
GetKey:           ret
HitBlock:         ret 4
InstallInterrupts: ret
IsSolid:          ret 4
MoveMushroom:     ret
PrintScore:       ret 10
RemoveInterrupts: ret
ResetMap:         ret
StartWin:         ret
StatePause:       ret
StateWin:         ret
WaitForTick:      ret
coin_timer: dw 0
elapsed: dw 0
keys: times 128 db 0
last_key: dw 0
mush: times 16 db 0
ticks: dw 0
txt_x: db 0
StateDone:        ret
