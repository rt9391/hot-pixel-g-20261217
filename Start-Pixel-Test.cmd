@echo off
call "%~dp0Start-Mod.cmd" -GameDirectory "D:\Games\Halls of Torment" -GameExecutable "D:\.artifacts\hot_global_light_play\HallsOfTorment.exe" %*
exit /b %errorlevel%
