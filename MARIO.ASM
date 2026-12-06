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
StateExit:                      ; never runs: the main loop stops first
    ret
;================================ DATA ================================
buffer_seg     dw 0             ; frame buffer segment
state          dw S_TITLE
menu           dw 0             ; 0 START GAME, 1 EXIT
timer          dw 0
state_table    dw StateTitle, StatePlay, StatePause, StateDying, StateLost
               dw StateWin, StateDone, StateOver, StateExit
palette  db 0,0,0, 63,63,63, 4,4,4, 54,10,6, 63,42,26, 34,18,4   ; 0-5
         db 8,14,48, 60,38,20, 38,16,4, 46,20,6, 63,52,8, 44,28,0 ; 6-B
         db 6,40,6, 30,58,22, 0,20,0, 38,22,10                    ; C-F
         db 23,37,63, 6,8,30                                      ; 16-17
txt_title1 db "SUPER MARIO", 0
txt_title2 db "ENGINE", 0
txt_start  db "START GAME", 0
txt_exit   db "EXIT", 0
txt_team1  db "COAL PROJECT - BCS-3E", 0     ; section
txt_team2  db "ABDULLAH SULTAN  25F-0716", 0 ; team members and
txt_team3  db "MARYAM HASSAN    25F-0811", 0 ; roll numbers
txt_help   db "UP/DOWN + ENTER  ESC=EXIT", 0
title_texts dw 72,18,txt_title1,RED,2, 70,16,txt_title1,YELLOW,2
            dw 112,36,txt_title2,WHITE,2, 120,62,txt_start,WHITE,1
            dw 144,78,txt_exit,WHITE,1, 48,94,txt_team1,YELLOW,1
            dw 48,105,txt_team2,WHITE,1, 48,116,txt_team3,WHITE,1
            dw 60,128,txt_help,GOLD,1, -1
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

; ---- not written yet: empty stubs, replaced in later commits ----
DrawMap:          ret
GetKey:           ret
InstallInterrupts: ret
NewGame:          ret
RemoveInterrupts: ret
ResetMap:         ret
StatePlay:        ret
StateWin:         ret
WaitForTick:      ret
camera_x: dw 0
last_key: dw 0
StateDone:        ret
StatePause:       ret
StateDying:       ret
StateOver:        ret
StateLost:        ret
