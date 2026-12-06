@echo off
rem Double-click this file in Windows: opens DOSBox in this folder,
rem builds the game with BUILD.BAT and starts it.
cd /d "%~dp0"
"C:\Program Files (x86)\DOSBox-0.74-3\DOSBox.exe" -conf MARIO.CONF -noconsole -c "mount c ." -c "c:" -c "call build" -c "mario"
