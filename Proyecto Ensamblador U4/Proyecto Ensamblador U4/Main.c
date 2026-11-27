// Materia: Lenguajes de Interfaz
// Alumno: Sotelo Izaguirre José Ángel
// Horario: 10-11
// Docente: Dr. José Luis Medina Jiménez
// Proyecto Unidad 4: Estación de monitoreo (simulado con USB)
// Descripción: Programa principal en C, solo controla el orden de las etapas: esperar la memoria USB, detectarla,
// abrir el archivo, mostrar las lecturas, guardar los resultados y volver a esperar. Todos los procedimientos están
// en Estacion.asm

// Códigos de estado que recibe MostrarEstado
#define EST_ESPERANDO 0 // Esperando memoria USB
#define EST_DETECTADA 1 // USB detectada
#define EST_LEYENDO 2 // Leyendo archivo
#define EST_LECTURA 3 // Lectura n: temperatura
#define EST_TERMINADO 4 // Proceso terminado
#define EST_ERR_LECTURAS 5 // Error al abrir lecturas.csv
#define EST_ERR_ESCRITURA 6 // Error al escribir resultados.csv

#define PAUSA_ESTADO_MS 3000 // Tiempo que se deja visible "USB detectada" y "Leyendo archivo..."

// Llamado de los procedimientos de ensamblador
void _stdcall IniciarConsola(void); // Prepara la consola y la lista de unidades
void _stdcall Pausa(int milisegundos); // Espera el tiempo indicado
void _stdcall MostrarEstado(int estado, int numero); // Escribe el mensaje y el color del estado
int _stdcall EsperarUSB(void); // Espera una unidad con sensor.ini válido y regresa su letra
int _stdcall ObtenerIntervalo(void); // Regresa el INTERVALO_MS de sensor.ini
int _stdcall CargarLecturas(int letra); // Lee lecturas.csv
int _stdcall SiguienteLectura(void); // Regresa el número de lectura o 0 si ya no hay
int _stdcall GuardarResultados(int letra); // Crea resultados.csv
int _stdcall GuardarHistorial(void); // Agrega las filas de la sesión a historial.csv
void _stdcall EsperarRetiro(int letra);

int main(void) {
	int unidad; // Letra de la unidad detectada
	int intervalo; 
	int n; // Número de la lectura actual
	int total; // Lecturas mostradas en la sesión

	IniciarConsola(); // Las unidades que ya estén conectadas también se revisan

	while (1) { // El programa queda abierto, cada vuelta es una sesión
		// 1. Esperar
		MostrarEstado(EST_ESPERANDO, 0);

		// 2. Detectar la memoria (regresa cuando aparece una unidad con sensor.ini válido)
		unidad = EsperarUSB();
		MostrarEstado(EST_DETECTADA, 0);
		Pausa(PAUSA_ESTADO_MS);

		// 3. Abrir el archivo
		MostrarEstado(EST_LEYENDO, 0);
		Pausa(PAUSA_ESTADO_MS);

		// 4. Mostrar las lecturas, una por intervalo y sobre el mismo renglón
		total = 0;
		if (CargarLecturas(unidad) == 1) { // Solo se muestra si lecturas.csv se pudo leer
			intervalo = ObtenerIntervalo(); // Tiempo indicado en sensor.ini
			n = SiguienteLectura(); // Regresa 0 cuando ya no hay más lecturas
			while (n != 0) {
			MostrarEstado(EST_LECTURA, n);
			total = n;
			Pausa(intervalo);
			n = SiguienteLectura();
			}
		}

		if (total == 0) { // Falta lecturas.csv, no se pudo abrir o no tiene ninguna temperatura
			MostrarEstado(EST_ERR_LECTURAS, 0); // El error se mantiene hasta retirar la memoria
		}
		else {
			// 5. Guardar y finalizar
			if (GuardarResultados(unidad) == 1) {
				GuardarHistorial();
				MostrarEstado(EST_TERMINADO, 0);
			}
			else {
				MostrarEstado(EST_ERR_ESCRITURA, 0);
			}
		}

		// 6. Mantener el estado final hasta que retiren la memoria; después el ciclo vuelve a esperar
		EsperarRetiro(unidad);
	}

	return 0;
}