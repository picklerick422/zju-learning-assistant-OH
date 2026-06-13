@echo off
@rem hvigor 命令行入口（Windows）。委托到 hvigor\hvigor-wrapper.js。
@rem 用法同官方：hvigorw assembleHap --no-daemon 等。
setlocal

set "DIR=%~dp0"
set "WRAPPER=%DIR%hvigor\hvigor-wrapper.js"

where node >nul 2>nul
if %errorlevel%==0 (
  node "%WRAPPER%" %*
) else (
  echo [hvigorw] 找不到 node，请确保 node 在 PATH 中
  exit /b 1
)

endlocal
