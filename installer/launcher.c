// Diversion Live Monitor - startet die Oberflaeche ohne Konsolenfenster, nur eine Instanz
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <shlobj.h>
#include <wchar.h>
#define TITLE L"Diversion Live Monitor"
static int fail(const wchar_t *t){MessageBoxW(NULL,t,TITLE,MB_ICONERROR|MB_OK);return 1;}
int WINAPI wWinMain(HINSTANCE h,HINSTANCE p,PWSTR c,int n){
  (void)h;(void)p;(void)c;(void)n;
  SetCurrentProcessExplicitAppUserModelID(L"Diversion.LiveMonitor");
  HANDLE m=CreateMutexW(NULL,FALSE,L"DiversionLiveMonitorApp");
  if(m && GetLastError()==ERROR_ALREADY_EXISTS){
    HWND w=FindWindowW(NULL,TITLE);
    if(w){ if(IsIconic(w)) ShowWindow(w,SW_RESTORE); SetForegroundWindow(w); }
    return 0;
  }
  wchar_t dir[2048],ps[MAX_PATH],script[2200],cmd[4600];
  DWORD l=GetModuleFileNameW(NULL,dir,2048); if(!l||l>=2048) return fail(L"Programmordner nicht lesbar.");
  wchar_t *s=wcsrchr(dir,L'\\'); if(!s) return 1; *s=0;
  swprintf(script,2200,L"%ls\\Monitor.ps1",dir);
  if(GetFileAttributesW(script)==INVALID_FILE_ATTRIBUTES) return fail(L"Monitor.ps1 fehlt. Bitte das Programm neu installieren.");
  if(!GetSystemDirectoryW(ps,MAX_PATH-60)) return 1;
  wcscat(ps,L"\\WindowsPowerShell\\v1.0\\powershell.exe");
  swprintf(cmd,4600,L"\"%ls\" -NoProfile -STA -ExecutionPolicy Bypass -File \"%ls\"",ps,script);
  STARTUPINFOW si; PROCESS_INFORMATION pi; ZeroMemory(&si,sizeof si); si.cb=sizeof si;
  if(!CreateProcessW(ps,cmd,NULL,NULL,FALSE,CREATE_NO_WINDOW,NULL,dir,&si,&pi)) return fail(L"Windows PowerShell konnte nicht gestartet werden.");
  AllowSetForegroundWindow(pi.dwProcessId);
  CloseHandle(pi.hThread);
  WaitForSingleObject(pi.hProcess,INFINITE);
  DWORD rc=0; GetExitCodeProcess(pi.hProcess,&rc); CloseHandle(pi.hProcess);
  if(rc) return fail(L"Der Monitor wurde unerwartet beendet. Details stehen in Monitor-Fehler.log im Ordner %LOCALAPPDATA%\\DiversionMonitor.");
  return 0;
}
