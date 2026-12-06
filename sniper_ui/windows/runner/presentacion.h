#ifndef RUNNER_PRESENTACION_H_
#define RUNNER_PRESENTACION_H_

#include <functional>

// Presentacion al abrir (solo Windows): el logo flotando en el centro de la pantalla, sin cuadro.
// La ventana de Flutter no deja pasar la transparencia en Windows, asi que el logo se pinta en una
// ventana propia con transparencia por pixel. Dura unos 4 s (un clic la salta) y al terminar llama a
// |al_terminar|, que es cuando se muestra el panel.
//
// Devuelve false si no se pudo mostrar (falta la imagen...): entonces no se llama a |al_terminar|.
bool IniciarPresentacion(std::function<void()> al_terminar);

#endif  // RUNNER_PRESENTACION_H_
