@echo off
REM Arranca ShopBot con doble clic. Si faltan Python 3 u Ollama ofrece instalarlos (winget),
REM crea el venv, instala dependencias, baja el modelo, lo carga en memoria y abre la app.
setlocal EnableExtensions
cd /d "%~dp0"

REM ---------- 1) Python ----------
python --version >nul 2>&1
if not errorlevel 1 goto python_ok
echo Falta Python 3.
where winget >nul 2>&1
if errorlevel 1 goto python_manual
set "R=s"
set /p R="Instalarlo ahora con winget? [S/n] "
if /i "%R%"=="n" goto python_manual
winget install -e --id Python.Python.3.12 --accept-package-agreements --accept-source-agreements
echo.
echo Python instalado. CERRA esta ventana y volve a abrir iniciar.bat para que Windows lo detecte.
pause
exit /b 0
:python_manual
echo Instalalo desde https://www.python.org y marca "Add to PATH". Despues volve a abrir este archivo.
pause
exit /b 1
:python_ok

REM ---------- 2) venv y dependencias ----------
if not exist venv\Scripts\python.exe (
  echo ^>^> Creando entorno virtual...
  python -m venv venv
  if errorlevel 1 ( echo Fallo la creacion del venv. & pause & exit /b 1 )
)
call venv\Scripts\activate.bat
if not exist venv\.deps_ok (
  echo ^>^> Instalando dependencias, solo la primera vez...
  pip install -q -r requirements.txt
  if errorlevel 1 ( echo Fallo la instalacion de dependencias. & pause & exit /b 1 )
  echo ok> venv\.deps_ok
)

REM ---------- 3) .env ----------
if not exist .env (
  if exist .env.example ( copy .env.example .env >nul ) else ( echo MODELO=llama3.2> .env )
)
set "MODELO=llama3.2"
for /f "tokens=1,* delims==" %%a in ('findstr /b "MODELO=" .env') do set "MODELO=%%b"

REM ---------- 4) Ollama ----------
if exist "%LOCALAPPDATA%\Programs\Ollama\ollama.exe" set "PATH=%PATH%;%LOCALAPPDATA%\Programs\Ollama"
where ollama >nul 2>&1
if not errorlevel 1 goto ollama_inst
echo Falta Ollama.
where winget >nul 2>&1
if errorlevel 1 goto ollama_manual
set "R=s"
set /p R="Instalarlo ahora con winget? [S/n] "
if /i "%R%"=="n" goto ollama_manual
winget install -e --id Ollama.Ollama --accept-package-agreements --accept-source-agreements
if exist "%LOCALAPPDATA%\Programs\Ollama\ollama.exe" set "PATH=%PATH%;%LOCALAPPDATA%\Programs\Ollama"
where ollama >nul 2>&1
if not errorlevel 1 goto ollama_inst
echo Ollama se instalo, pero Windows todavia no lo encuentra. CERRA esta ventana y volve a abrir iniciar.bat.
pause
exit /b 0
:ollama_manual
echo Instalalo desde https://ollama.com y volve a abrir este archivo.
pause
exit /b 1
:ollama_inst

REM ---------- 5) Ollama andando ----------
curl -s http://localhost:11434 >nul 2>&1
if not errorlevel 1 goto ollama_ok
echo ^>^> Iniciando Ollama...
start "Ollama" /min ollama serve
set /a intentos=0
:esperar
timeout /t 1 >nul
set /a intentos+=1
curl -s http://localhost:11434 >nul 2>&1
if not errorlevel 1 goto ollama_ok
if %intentos% lss 30 goto esperar
echo Ollama no arranco. Abrilo a mano y volve a probar.
pause
exit /b 1
:ollama_ok

REM ---------- 6) modelo ----------
ollama list | findstr /b /c:"%MODELO%" >nul
if errorlevel 1 (
  echo ^>^> Bajando el modelo %MODELO%, son unos 2 GB y puede tardar unos minutos...
  ollama pull %MODELO%
)

REM ---------- 7) cargar el modelo en memoria (evita el timeout del primer mensaje) ----------
echo ^>^> Cargando el modelo en memoria. Sin GPU puede tardar un par de minutos...
curl -s -m 600 http://localhost:11434/api/generate -d "{\"model\":\"%MODELO%\",\"keep_alive\":\"30m\"}" >nul 2>&1

REM ---------- 8) streamlit sin pregunta de email ----------
if not exist "%USERPROFILE%\.streamlit\credentials.toml" (
  mkdir "%USERPROFILE%\.streamlit" 2>nul
  ( echo [general] & echo email = "" ) > "%USERPROFILE%\.streamlit\credentials.toml"
)

echo ^>^> Listo. Abriendo ShopBot en http://localhost:8501  ^(Ctrl+C para cerrar^)
python -m streamlit run src\streamlit_chatbot.py
pause
