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

; ---- not written yet: empty stubs, replaced in later commits ----
InstallInterrupts: ret
RemoveInterrupts: ret
ResetMap:         ret
StateTitle:       ret
StateWin:         ret
WaitForTick:      ret
StateDone:        ret
StatePlay:        ret
StateOver:        ret
StatePause:       ret
StateDying:       ret
StateExit:        ret
StateLost:        ret
