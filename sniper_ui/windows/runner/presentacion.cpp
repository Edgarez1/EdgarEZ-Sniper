#include "presentacion.h"

#include <windows.h>

#include <objidl.h>

#include <algorithm>
#include <string>

// gdiplus.h usa las macros min/max de Windows, que el proyecto desactiva (NOMINMAX).
namespace Gdiplus {
using std::max;
using std::min;
}  // namespace Gdiplus
#pragma warning(push, 0)
#include <gdiplus.h>
#pragma warning(pop)

#include <flutter_windows.h>

namespace {

constexpr wchar_t kClase[] = L"SNIPER_PRESENTACION";
constexpr wchar_t kImagen[] = L"\\data\\flutter_assets\\assets\\sniper_logo_marca.png";
constexpr UINT_PTR kReloj = 1;
constexpr double kDuraMs = 4000;   // cuanto se queda el logo (igual que en Linux)
constexpr double kEntraMs = 700;   // aparicion suave
constexpr double kCreceMs = 900;   // crece de 92 % a 100 %
constexpr double kSaleMs = 350;    // desvanecido al salir

struct Estado {
  HWND ventana = nullptr;
  ULONG_PTR gdi = 0;
  Gdiplus::Bitmap* logo = nullptr;
  Gdiplus::Bitmap* lienzo = nullptr;  // dibuja directo sobre |puntos| (32 bits con alfa premultiplicado)
  HDC memoria = nullptr;
  HBITMAP mapa = nullptr;
  HGDIOBJ anterior = nullptr;
  void* puntos = nullptr;
  int lado = 0;
  POINT posicion{};
  ULONGLONG inicio = 0;
  ULONGLONG salida = 0;  // 0 mientras no este saliendo
  BYTE alfa = 0;
  BYTE alfa_al_salir = 255;
  bool completo = false;  // ya se pinto a tamaño completo: despues solo cambia la opacidad
  std::function<void()> al_terminar;
};

Estado* g = nullptr;

double Suave2(double t) { return 1 - (1 - t) * (1 - t); }
double Suave3(double t) { return 1 - (1 - t) * (1 - t) * (1 - t); }

void Presentar() {
  BLENDFUNCTION mezcla = {AC_SRC_OVER, 0, g->alfa, AC_SRC_ALPHA};
  POINT origen = {0, 0};
  SIZE medida = {g->lado, g->lado};
  HDC pantalla = GetDC(nullptr);
  UpdateLayeredWindow(g->ventana, pantalla, &g->posicion, &medida, g->memoria, &origen, 0, &mezcla, ULW_ALPHA);
  ReleaseDC(nullptr, pantalla);
}

void Dibujar(double escala) {
  Gdiplus::Graphics dibujo(g->lienzo);
  dibujo.SetCompositingMode(Gdiplus::CompositingModeSourceCopy);
  dibujo.Clear(Gdiplus::Color(0, 0, 0, 0));
  dibujo.SetCompositingMode(Gdiplus::CompositingModeSourceOver);
  dibujo.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
  dibujo.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
  const float lado = static_cast<float>(g->lado * escala);
  const float margen = (g->lado - lado) / 2;
  Gdiplus::ImageAttributes bordes;
  bordes.SetWrapMode(Gdiplus::WrapModeTileFlipXY);  // sin linea oscura en la orilla al reducir
  dibujo.DrawImage(g->logo, Gdiplus::RectF(margen, margen, lado, lado), 0, 0,
                   static_cast<float>(g->logo->GetWidth()), static_cast<float>(g->logo->GetHeight()),
                   Gdiplus::UnitPixel, &bordes);
}

void Salir() {
  if (g->salida) return;
  g->salida = GetTickCount64();
  g->alfa_al_salir = g->alfa;
  if (g->al_terminar) {
    auto aviso = std::move(g->al_terminar);
    g->al_terminar = nullptr;
    aviso();  // el panel aparece mientras el logo se desvanece
  }
}

void Paso() {
  const ULONGLONG ahora = GetTickCount64();
  if (g->salida) {
    const double p = (ahora - g->salida) / kSaleMs;
    if (p >= 1) {
      DestroyWindow(g->ventana);
      return;
    }
    g->alfa = static_cast<BYTE>(g->alfa_al_salir * (1 - p));
    Presentar();
    return;
  }
  const double t = static_cast<double>(ahora - g->inicio);
  if (t >= kDuraMs) {
    Salir();
    return;
  }
  if (g->completo) return;  // quieto hasta que toque salir
  const double crece = std::min(t / kCreceMs, 1.0);
  g->alfa = static_cast<BYTE>(255 * Suave2(std::min(t / kEntraMs, 1.0)));
  Dibujar(0.92 + 0.08 * Suave3(crece));
  Presentar();
  g->completo = crece >= 1;
}

void Liberar() {
  if (!g) return;
  delete g->lienzo;
  delete g->logo;
  if (g->memoria) {
    SelectObject(g->memoria, g->anterior);
    DeleteDC(g->memoria);
  }
  if (g->mapa) DeleteObject(g->mapa);
  if (g->gdi) Gdiplus::GdiplusShutdown(g->gdi);
  auto aviso = std::move(g->al_terminar);
  delete g;
  g = nullptr;
  if (aviso) aviso();  // por si la cerraron antes de tiempo: el panel no se queda oculto
}

LRESULT CALLBACK Proceso(HWND ventana, UINT mensaje, WPARAM w, LPARAM l) noexcept {
  switch (mensaje) {
    case WM_TIMER:
      if (g) Paso();
      return 0;
    case WM_LBUTTONDOWN:
    case WM_RBUTTONDOWN:
      if (g) Salir();
      return 0;
    case WM_DESTROY:
      KillTimer(ventana, kReloj);
      Liberar();
      return 0;
  }
  return DefWindowProc(ventana, mensaje, w, l);
}

}  // namespace

bool IniciarPresentacion(std::function<void()> al_terminar) {
  if (g) return false;

  wchar_t ruta[MAX_PATH];
  const DWORD n = GetModuleFileNameW(nullptr, ruta, MAX_PATH);
  if (n == 0 || n >= MAX_PATH) return false;
  std::wstring imagen(ruta);
  imagen = imagen.substr(0, imagen.find_last_of(L'\\')) + kImagen;

  g = new Estado();
  Gdiplus::GdiplusStartupInput arranque;
  if (Gdiplus::GdiplusStartup(&g->gdi, &arranque, nullptr) != Gdiplus::Ok) {
    g->gdi = 0;
    Liberar();
    return false;
  }
  g->logo = Gdiplus::Bitmap::FromFile(imagen.c_str());
  if (!g->logo || g->logo->GetLastStatus() != Gdiplus::Ok || g->logo->GetWidth() == 0) {
    Liberar();
    return false;
  }

  // En el centro de la zona util de la pantalla principal, al 55 % de su alto (como en Linux).
  RECT zona;
  SystemParametersInfo(SPI_GETWORKAREA, 0, &zona, 0);
  const POINT esquina = {zona.left, zona.top};
  const double escala = FlutterDesktopGetDpiForMonitor(MonitorFromPoint(esquina, MONITOR_DEFAULTTOPRIMARY)) / 96.0;
  const int ancho = zona.right - zona.left, alto = zona.bottom - zona.top;
  g->lado = static_cast<int>(std::clamp(alto * 0.55, 300.0 * escala, 720.0 * escala));
  g->lado = std::min(g->lado, std::min(ancho, alto));
  g->posicion = {zona.left + (ancho - g->lado) / 2, zona.top + (alto - g->lado) / 2};

  BITMAPINFO formato = {};
  formato.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  formato.bmiHeader.biWidth = g->lado;
  formato.bmiHeader.biHeight = -g->lado;  // de arriba hacia abajo
  formato.bmiHeader.biPlanes = 1;
  formato.bmiHeader.biBitCount = 32;
  formato.bmiHeader.biCompression = BI_RGB;
  g->memoria = CreateCompatibleDC(nullptr);
  g->mapa = CreateDIBSection(g->memoria, &formato, DIB_RGB_COLORS, &g->puntos, nullptr, 0);
  if (!g->memoria || !g->mapa || !g->puntos) {
    Liberar();
    return false;
  }
  g->anterior = SelectObject(g->memoria, g->mapa);
  g->lienzo = new Gdiplus::Bitmap(g->lado, g->lado, g->lado * 4, PixelFormat32bppPARGB, static_cast<BYTE*>(g->puntos));

  WNDCLASS clase = {};
  clase.lpfnWndProc = Proceso;
  clase.hInstance = GetModuleHandle(nullptr);
  clase.lpszClassName = kClase;
  clase.hCursor = LoadCursor(nullptr, IDC_ARROW);
  RegisterClass(&clase);
  g->ventana = CreateWindowEx(WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, kClase, L"Sniper", WS_POPUP,
                              g->posicion.x, g->posicion.y, g->lado, g->lado, nullptr, nullptr, clase.hInstance, nullptr);
  if (!g->ventana) {
    Liberar();
    return false;
  }

  g->al_terminar = std::move(al_terminar);
  g->inicio = GetTickCount64();
  Dibujar(0.92);
  Presentar();  // opacidad 0: todavia no se ve
  ShowWindow(g->ventana, SW_SHOWNOACTIVATE);
  SetTimer(g->ventana, kReloj, 15, nullptr);
  return true;
}
