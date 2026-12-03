;=======================================================================================
; AUTOBOOT.C65 - a one-line BASIC 65 program: 10 RUN "LOADER".
;
; A real MEGA65 runs AUTOBOOT.C65 from the mounted disk at power-on / reset, so a
; D81 copied to the SD card and set as the default disk starts the game with no
; typing. RUN (not BOOT/SYS) leaves the machine in the pristine BASIC65 state the
; loader's KERNAL LOADs need. Written as the disk's FIRST file so Xemu's -autoload
; (which runs the first file) takes the same path. Same idea as the template's
; tools/autoboot.py, built with 64tass so the build needs no Python.
;=======================================================================================

        * = $2001

        .word +                         ; link to the end marker
        .word 10                        ; line 10
        .byte $8A                       ; RUN token
        .text ' "loader"'               ; lower case: build.bat's 64tass -a turns it into
                                        ; PETSCII upper case (ASCII upper case would come
                                        ; out as shifted graphics characters)
        .byte 0
+       .word 0                         ; end of program
