; Materia: Lenguajes de Interfaz
; Alumno: Sotelo Izaguirre José Ángel
; Horario: 10-11
; Docente: Dr. José Luis Medina Jiménez
; Proyecto Unidad 4 - Estación de monitoreo (simulado con USB)
; Descripción: Módulo en ensamblador con todos los procedimientos del proyecto, que se llaman desde main.c. Detecta la memoria 
; USB con GetLogicalDrives y operaciones de bits, también si ya estaba conectada al iniciar el programa. Lee sensor.ini 
; (SITIO, INTERVALO_MS y RESPONSABLE opcional) y lecturas.csv, muestra cada estado con su mensaje y su color en un renglón fijo 
; de la consola y guarda resultados.csv en la misma memoria. Al retirar la memoria vuelve a esperar una nueva conexión. 


INCLUDE Irvine32.inc
option casemap:none ; Distingue mayúsculas y minúsculas para que los nombres coincidan con los de C

;Funciones de Windows que se llaman con INVOKE
GetLogicalDrives PROTO STDCALL ; Función de Windows que devuelve en EAX una máscara de bits de unidades
GetFileAttributesA PROTO STDCALL, lpFileName:PTR BYTE ; Devuelve en EAX 0FFFFFFFFh si el archivo no existe
GetPrivateProfileStringA PROTO STDCALL, lpAppName:PTR BYTE, lpKeyName:PTR BYTE, lpDefault:PTR BYTE, lpReturnedString:PTR BYTE, nSize:DWORD, lpFileName:PTR BYTE ; Lee una clave de texto de un archivo .ini
GetPrivateProfileIntA PROTO STDCALL, lpAppName:PTR BYTE, lpKeyName:PTR BYTE, nDefault:DWORD, lpFileName:PTR BYTE ; Lee una clave numérica de un archivo .ini
SetErrorMode PROTO STDCALL, uMode:DWORD ; Evita cuadros de error al revisar unidades sin disco (lectores de tarjetas)

;Constantes de la pantalla
FILA_ESTADO = 5 ; Renglón fijo de la consola donde se escriben todos los mensajes
COL_ESTADO = 2 ; Columna donde empiezan los mensajes
ANCHO_CAMPO = 80 ; Caracteres que se borran antes de cada mensaje

;Colores que se van a utilizar en el programa
COLOR_GRIS = 7 
COLOR_CIAN = 3
COLOR_LEYENDO = 15 + (1*16) ; Blanco sobre azul: letra + (fondo x 16)
COLOR_VERDE = 10
COLOR_ROJO = 12 

;Constantes de los estados
EST_ESPERANDO = 0
EST_DETECTADA = 1
EST_LEYENDO = 2
EST_LECTURA = 3
EST_TERMINADO = 4
EST_ERR_LECTURAS = 5
EST_ERR_ESCRITURA = 6

;Constantes de la detección y los archivos
PERIODO_MS = 500 ; Cada cuánto se revisan las unidades
REINTENTOS = 6 ; Veces que se intenta leer sensor.ini en una unidad antes de ignorarla
MAX_SITIO = 64 ; Tamaño del buffer del sitio, incluido el 00h (63 caracteres)
MAX_RESP = 64 ; Tamaño del buffer del responsable, incluido el 00h (63 caracteres)
CAP_CSV = 16384 ; Tamaño del buffer de lecturas.csv
CAP_SALIDA = 131072 ; Tamaño del buffer de resultados.csv
ATRIB_INVALIDO = 0FFFFFFFFh ; Resultado de GetFileAttributesA cuando el archivo no existe
SEM_FALLAS_CRITICAS = 1 ; Windows no muestra el cuadro "no hay disco en la unidad"
ACCESO_AGREGAR = 4 ; FILE_APPEND_DATA: toda escritura se agrega al final del archivo

EscribirRenglon MACRO atributo, texto ; Recibe el color y el nombre de una variable. Modifica EAX, EDX y los registros que usan PreparaRenglon
    mov eax, atributo ; EAX = color del mensaje
    call PrepararRenglon ; Se pone el color y se borra el campo completo
    mov edx, OFFSET texto ; EDX recibe la dirección de la cadena
    call WriteString ; Se escribe el mensaje desde el inicio del campo
ENDM

EscribirCadena MACRO texto ;Recibe el nombre completo de una variable BYTE y la escribe encima, modifica EDX
    mov edx, OFFSET texto ; EDX recibe la dirección de la cadena
    call WriteString ; Se escribe a continuación del texto anterior
ENDM

.data
;Mensajes de cada estado
msgEsperando BYTE "Esperando memoria USB...", 0
msgDetectada BYTE "USB detectada: ", 0
msgResponsable BYTE "  Responsable: ", 0
msgLeyendo BYTE "Leyendo archivo...", 0
msgLectura BYTE "Lectura ", 0
msgDosPuntos BYTE ": ", 0
msgGrados BYTE " C", 0
msgTerminado BYTE "Proceso terminado. Puede retirar la USB.", 0
msgErrLect BYTE "Error al abrir lecturas.csv", 0
msgErrEscr BYTE "Error al escribir resultados.csv", 0
espacios BYTE ANCHO_CAMPO DUP(' '), 0 ; Espacios con los que se borra el campo completo

;Rutas de los archivos de la memoria, la letra X se sustituye por la letra de la unidad detectada
rutaIni BYTE "X:\sensor.ini", 0
rutaCsv BYTE "X:\lecturas.csv", 0
rutaRes BYTE "X:\resultados.csv", 0
;Ruta para generar un historial
rutaHist BYTE "historial.csv", 0 ; Historial en la computadora (carpeta desde la que se ejecuta el programa)

;Nombres que se buscan dentro de sensor.ini
seccionIni BYTE "sensor", 0 ; Sección [sensor]
claveSitio BYTE "SITIO", 0
claveResp BYTE "RESPONSABLE", 0 ; MODIFICACIÓN AGREGADA AL ARCHIVO ORIGINAL DADO POR EL PROFE
claveInter BYTE "INTERVALO_MS", 0 
valorVacio BYTE 0 ; Valor que regresa GetPrivateProfileStringA si la clave no existe

;Textos que se escriben en resultados.csv
encResultados BYTE "sitio,numero,temperatura_c", 0dh, 0ah, 0 ; Encabezado del archivo
LEN_ENC = LENGTHOF encResultados - 1 ; Bytes del encabezado sin el 00h, se omiten si el historial ya existe
coma BYTE ",", 0 ; Separador de columnas
saltoLinea BYTE 0dh, 0ah, 0 ; Fin de cada fila

;Buffers usados en el programa
bufCsv BYTE CAP_CSV DUP(0) ; Contenido de lecturas.csv
bufSalida BYTE CAP_SALIDA DUP(0) ; Contenido que se guardará en resultados.csv
sitio BYTE MAX_SITIO DUP(0) ; Nombre del sitio leído de sensor.ini
responsable BYTE MAX_RESP DUP(0) ; Responsable leído de sensor.ini (opcional)
lectura BYTE 16 DUP(0) ; Última temperatura leída, como texto
numTexto BYTE 12 DUP(0) ; Buffer para conversiones decimales

;Variables usadas en el programa
mascaraAnterior DWORD 0 ; Máscara de unidades de la consulta anterior (bit 0 = A, bit 1 = B, ...)
mascaraActual DWORD 0 ; Máscara de unidades de la consulta actual
mascaraPend DWORD 0 ; Unidades nuevas que todavía no se resuelven
intentos DWORD 0 ; Consultas seguidas en las que ninguna unidad pendiente tuvo sensor.ini
letraActiva DWORD 0 ; Letra de la unidad que se está procesando, por ejemplo 'E'
intervalo DWORD 0 ; INTERVALO_MS leído de sensor.ini
posCsv DWORD 0 ; Dirección del siguiente byte por leer de bufCsv
numLectura DWORD 0 ; Número de la última lectura procesada
posSalida DWORD 0 ; Cantidad de bytes armados en bufSalida
handleArchivo DWORD 0 ; Identificador del archivo abierto
bytesLeidos DWORD 0 ; Bytes que entregó ReadFile
bytesEscritos DWORD 0 ; Bytes que escribió WriteFile

.code

convertirDecimal PROC USES eax ebx ecx edx esi ;Convierte un número en su cadena decimal terminada en 00h
    ;Entradas: EAX = número, ESI = dirección del buffer de al menos 11 bytes
    mov ecx, 0 ; Contador de dígitos

    extraerDigitos:
        mov edx, 0
        mov ebx, 10 ; Divisor para extraer el último dígito
        div ebx ; Cociente en EAX y residuo (dígito) en EDX
        push edx ; Se apila el dígito
        inc ecx
        cmp eax, 0
        jne extraerDigitos

    construirCadena:
        pop edx ; Los dígitos salen en orden LIFO
        add dl, '0' ; Se convierte el dígito en su carácter ASCII
        mov [esi], dl
        inc esi
        loop construirCadena

    mov dl, 0 ; Terminador nulo
    mov [esi], dl
    ret
convertirDecimal ENDP

PonerLetraRutas PROC USES eax ;Escribe la letra de la unidad en las tres rutas de archivo
    ;Entradas: AL = letra de la unidad
    ;Salidas: rutaIni, rutaCsv y rutaRes quedan con esa letra
    mov rutaIni[0], al ; Se sustituye la X de X:\sensor.ini
    mov rutaCsv[0], al ; Se sustituye la X de X:\lecturas.csv
    mov rutaRes[0], al ; Se sustituye la X de X:\resultados.csv
    ret
PonerLetraRutas ENDP

AgregarCadena PROC USES eax ebx edx ;Agrega una cadena, sin su 00h, al final de bufSalida
    ;Entradas: EDX = dirección de la cadena
    ;Salidas: la cadena queda en bufSalida y posSalida avanza
    mov ebx, posSalida ; EBX es la posición actual dentro de bufSalida

    cicloAgregar:
        mov al, [edx]
        cmp al, 0 ; El 00h no se copia
        je finAgregar
        mov bufSalida[ebx], al ; Se copia el carácter a bufSalida
        inc ebx
        inc edx
        jmp cicloAgregar

    finAgregar:
        mov posSalida, ebx ; Se guarda la nueva posición
        ret
AgregarCadena ENDP

PrepararRenglon PROC USES eax ecx edx ;Pone el color, borra el campo completo y deja el cursor al inicio del campo
    ;Entradas: EAX = color (fondo*16 + letra)
    call SetTextColor ; El color se pone primero para que el borrado también salga con el fondo correcto

    mov dl, COL_ESTADO ; Columna
    mov dh, FILA_ESTADO ; Fila
    call Gotoxy
    mov edx, OFFSET espacios ; Se escriben espacios sobre todo el campo para eliminar caracteres sobrantes
    call WriteString

    mov dl, COL_ESTADO ; El cursor regresa al inicio del campo
    mov dh, FILA_ESTADO
    call Gotoxy
    ret
PrepararRenglon ENDP

LeerPerfil PROC USES ebx ecx edx esi edi ;Revisa si la unidad activa tiene un sensor.ini válido y lo lee
    ;Entradas: letraActiva con la letra de la unidad
    ;Salidas: EAX = 1 si el perfil es válido (sitio no vacío e intervalo mayor que cero) o 0 si no
    mov eax, letraActiva
    call PonerLetraRutas ; Las rutas quedan con la letra de la unidad

    INVOKE GetFileAttributesA, OFFSET rutaIni ; EAX = atributos del archivo
    cmp eax, ATRIB_INVALIDO ; Si no existe X:\sensor.ini la unidad no tiene perfil
    je perfilNo

    INVOKE GetPrivateProfileStringA, OFFSET seccionIni, OFFSET claveSitio, OFFSET valorVacio, OFFSET sitio, MAX_SITIO, OFFSET rutaIni
    cmp eax, 0 ; EAX = caracteres copiados, 0 si falta SITIO o está vacío
    je perfilNo

    INVOKE GetPrivateProfileStringA, OFFSET seccionIni, OFFSET claveResp, OFFSET valorVacio, OFFSET responsable, MAX_RESP, OFFSET rutaIni ; RESPONSABLE es opcional: si falta, el buffer queda vacío y el perfil sigue siendo válido

    INVOKE GetPrivateProfileIntA, OFFSET seccionIni, OFFSET claveInter, 0, OFFSET rutaIni
    cmp eax, 0 ; EAX = 0 si falta INTERVALO_MS o no es un número válido
    je perfilNo
    mov intervalo, eax ; Se guarda el intervalo en milisegundos
    mov eax, 1 ; Perfil válido
    jmp finPerfil

    perfilNo: ;Se retorna en caso de que la unidad no tenga perfil válido
        mov eax, 0

    finPerfil:
        ret
LeerPerfil ENDP

IniciarConsola PROC PUBLIC ;Prepara la consola: color inicial, pantalla limpia y lista de unidades vacía, se llama desde main
    ;Salidas: mascaraAnterior = 0
    ;Registros modificados: EAX, ECX, EDX
    INVOKE SetErrorMode, SEM_FALLAS_CRITICAS ; Se revisan todas las unidades y alguna puede no tener disco
    mov eax, COLOR_GRIS ; Letras gris claro sobre fondo negro
    call SetTextColor
    call Clrscr
    mov mascaraAnterior, 0 ; Ninguna unidad se considera ya revisada
    ret
IniciarConsola ENDP

Pausa PROC PUBLIC, milisegundos:DWORD ;Espera el tiempo indicado, se llama desde main
    ;Entradas: milisegundos (DWORD) por la pila
    ;Registros modificados: EAX
    mov eax, milisegundos ; EAX = tiempo de espera
    call Delay
    ret
Pausa ENDP

MostrarEstado PROC PUBLIC USES ebx esi edi, estado:DWORD, numero:DWORD ;Escribe en el renglón fijo el mensaje y el color de un estado, se llama desde el main
    ;Entradas: estado con el código EST_xxx y numero con el número de lectura, solo se usa en EST_LECTURA, por la pila
    ;Registros modificados: EAX, ECX, EDX
    mov eax, estado
    cmp eax, EST_ESPERANDO
    je pintarEsperando
    cmp eax, EST_DETECTADA
    je pintarDetectada
    cmp eax, EST_LEYENDO
    je pintarLeyendo
    cmp eax, EST_LECTURA
    je pintarLectura
    cmp eax, EST_TERMINADO
    je pintarTerminado
    cmp eax, EST_ERR_LECTURAS
    je pintarErrLect
    cmp eax, EST_ERR_ESCRITURA
    je pintarErrEscr
    jmp finEstado ; Código desconocido: no se escribe nada

    pintarEsperando: ;Estado 0: gris claro sobre negro
        EscribirRenglon COLOR_GRIS, msgEsperando
        jmp finEstado

    pintarDetectada: ;Estado 1: cian sobre negro
        EscribirRenglon COLOR_CIAN, msgDetectada
        EscribirCadena sitio ; USB detectada: Tanque_A
        cmp responsable[0], 0 ; Si no hay responsable no se agrega nada
        je finEstado
        EscribirCadena msgResponsable ; Se agrega "  Responsable: "
        EscribirCadena responsable
        jmp finEstado

    pintarLeyendo: ;Estado 2: blanco sobre azul
        EscribirRenglon COLOR_LEYENDO, msgLeyendo
        jmp finEstado

    pintarLectura: ;Estado 3: verde claro sobre negro
        EscribirRenglon COLOR_VERDE, msgLectura
        mov eax, numero ; EAX es el número de lectura
        call WriteDec ; Se muestra el número
        EscribirCadena msgDosPuntos
        EscribirCadena lectura ; Temperatura tal como viene en el CSV
        EscribirCadena msgGrados ; Lectura 1: 24.6 C
        jmp finEstado

    pintarTerminado: ;Estado 4: verde claro sobre negro
        EscribirRenglon COLOR_VERDE, msgTerminado
        jmp finEstado

    pintarErrLect: ;Estado 5: rojo claro sobre negro
        EscribirRenglon COLOR_ROJO, msgErrLect
        jmp finEstado

    pintarErrEscr: ;Estado 6: rojo claro sobre negro
        EscribirRenglon COLOR_ROJO, msgErrEscr

    finEstado:
        ret
MostrarEstado ENDP

EsperarUSB PROC PUBLIC USES ebx ecx edx ;Espera hasta que aparezca una unidad con un sensor.ini válido, también si ya estaba conectada, se llama desde main
    ;Salidas: EAX = letra de la unidad detectada, sitio, responsable e intervalo cargados
    mov mascaraPend, 0
    mov intentos, 0

    cicloEspera: ;Cada vuelta consulta las unidades de Windows
        mov eax, PERIODO_MS ; Se consultan las unidades periódicamente
        call Delay
        INVOKE GetLogicalDrives ; EAX = máscara de unidades
        mov mascaraActual, eax

        mov ebx, mascaraAnterior ; Unidades nuevas = actual AND (NOT anterior)
        not ebx ; 1 donde antes NO había unidad
        and ebx, eax ; y ahora sí hay
        mov mascaraAnterior, eax ; La consulta actual será la anterior de la próxima vuelta

        cmp ebx, 0
        je sinNuevas
        or mascaraPend, ebx ; Las nuevas se agregan a las pendientes por revisar
        mov intentos, 0 ; Con unidades nuevas se reinician los reintentos

    sinNuevas:
        mov eax, mascaraActual
        and mascaraPend, eax ; Si una unidad pendiente se retiró deja de estar pendiente
        cmp mascaraPend, 0
        je cicloEspera ; Sin unidades pendientes se sigue esperando

        mov edx, mascaraPend ; Se recorre una copia de la máscara bit por bit
        mov ecx, 0 ; ECX es el índice del bit, 0 = A

    revisarBit:
        test edx, 1 ; Bit en 1 = unidad pendiente
        jz siguienteBit
        mov eax, ecx
        add eax, 'A' ; Se convierte el índice en la letra de la unidad
        mov letraActiva, eax
        call LeerPerfil ; EAX = 1 si tiene un sensor.ini válido
        cmp eax, 1
        je usbEncontrada

    siguienteBit:
        shr edx, 1 ; Se pasa al bit de la siguiente unidad
        inc ecx
        cmp ecx, 26 ; Hay 26 letras, de la A a la Z
        jb revisarBit

        ;Ninguna unidad pendiente tuvo perfil. Una unidad recién conectada puede tardar en poder leerse,
        ;por eso se reintenta unas veces antes de ignorarla
        inc intentos
        cmp intentos, REINTENTOS
        jb cicloEspera
        mov mascaraPend, 0 ; Se descartan hasta que se retiren y se vuelvan a conectar
        jmp cicloEspera

    usbEncontrada: ;Se retorna la letra de la unidad con perfil válido
        mov eax, letraActiva
        ret
EsperarUSB ENDP

ObtenerIntervalo PROC PUBLIC ;Devuelve el INTERVALO_MS leído de sensor., se llama desde el main
    ;Salidas: EAX = milisegundos entre lecturas
    mov eax, intervalo
    ret
ObtenerIntervalo ENDP

CargarLecturas PROC PUBLIC USES ebx ecx edx esi, letra:DWORD ;Lee lecturas.csv completo, salta el encabezado y prepara la salida, se llama desde el main
    ;Entradas: letra (DWORD) con la letra de la unidad, por la pila
    ;Salidas: EAX = 1 si se pudo leer o 0 en caso contrario 
    mov eax, letra
    call PonerLetraRutas ; Las rutas quedan con la letra de la unidad

    INVOKE CreateFile, OFFSET rutaCsv, GENERIC_READ, FILE_SHARE_READ, 0, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, 0
    cmp eax, INVALID_HANDLE_VALUE ; Si falta lecturas.csv o no se puede abrir, el identificador es inválido
    je csvMalo
    mov handleArchivo, eax ; Se guarda el identificador del archivo

    INVOKE ReadFile, handleArchivo, OFFSET bufCsv, CAP_CSV - 1, OFFSET bytesLeidos, 0
    mov ebx, eax ; EBX = resultado de ReadFile, 0 si falló
    INVOKE CloseHandle, handleArchivo ; El archivo se cierra siempre
    cmp ebx, 0
    je csvMalo

    mov eax, bytesLeidos ; Solo se procesan los bytes que ReadFile indica haber entregado
    cmp eax, CAP_CSV - 1 ; Si llenó el buffer, el archivo no cabe completo
    jae csvMalo
    mov BYTE PTR bufCsv[eax], 0 ; 00h justo después del último byte leído

    mov esi, OFFSET bufCsv ; Se salta la primera línea, el encabezado temperatura_c

    saltarEncabezado:
        mov al, [esi]
        cmp al, 0 ; Archivo sin datos después del encabezado
        je csvMalo
        inc esi
        cmp al, 0ah ; El encabezado termina en el salto de línea
        jne saltarEncabezado

    mov posCsv, esi ; Las lecturas empiezan aquí
    mov numLectura, 0
    mov posSalida, 0
    mov edx, OFFSET encResultados ; La salida empieza con su encabezado
    call AgregarCadena
    mov eax, 1 ; Archivo leído correctamente
    jmp finCarga

    csvMalo: ;Función cuando no se pudo leer el archivo
        mov eax, 0

    finCarga:
        ret
CargarLecturas ENDP

SiguienteLectura PROC PUBLIC USES ebx ecx edx esi edi ;Toma la siguiente temperatura del CSV, la deja en lectura y agrega su fila a bufSalida, se llama desde el main
    ;Salidas: EAX = número de la lectura o 0 si ya no hay más,
    mov esi, posCsv ; ESI es la dirección dentro de bufCsv

    saltarVacias: ;Se ignoran saltos de línea y espacios, también las filas vacías del final
        mov al, [esi]
        cmp al, 0dh
        je saltarUno
        cmp al, 0ah
        je saltarUno
        cmp al, ' '
        jne finSaltar
    saltarUno:
        inc esi
        jmp saltarVacias

    finSaltar:
        cmp al, 0 ; Fin del archivo
        je sinMasLecturas
        cmp posSalida, CAP_SALIDA - 100 ; Protección: la fila siempre debe caber en bufSalida
        ja sinMasLecturas

        mov edi, OFFSET lectura ; EDI es la dirección del texto de la lectura
        mov ebx, 0 ; EBX es el índice dentro de lectura

    copiarLectura: ;Se copia el valor hasta el fin de la línea, máximo 15 caracteres
        cmp ebx, 15
        jae finCopiaLectura
        mov al, [esi]
        cmp al, 0dh ; Retorno de carro
        je finCopiaLectura
        cmp al, 0ah ; Salto de línea
        je finCopiaLectura
        cmp al, 0 ; Fin del texto
        je finCopiaLectura
        cmp al, ' '
        je finCopiaLectura
        cmp al, ','
        je finCopiaLectura
        mov [edi+ebx], al ; Se copia el carácter a lectura
        inc ebx
        inc esi
        jmp copiarLectura

    finCopiaLectura:
        mov BYTE PTR [edi+ebx], 0 ; Se cierra la cadena con 00h

    saltarResto: ;Se descarta lo que sobre de la línea
        mov al, [esi]
        cmp al, 0
        je finResto
        cmp al, 0ah
        je finResto
        inc esi
        jmp saltarResto

    finResto:
        mov posCsv, esi ; La próxima lectura empieza en la línea siguiente
        inc numLectura

        mov edx, OFFSET sitio ; Fila de salida: sitio,numero,temperatura
        call AgregarCadena
        mov edx, OFFSET coma
        call AgregarCadena
        mov eax, numLectura ; EAX es el número de lectura
        mov esi, OFFSET numTexto
        call convertirDecimal ; Se convierte el número a texto
        mov edx, OFFSET numTexto
        call AgregarCadena
        mov edx, OFFSET coma
        call AgregarCadena
        mov edx, OFFSET lectura ; La temperatura se copia como texto
        call AgregarCadena
        mov edx, OFFSET saltoLinea
        call AgregarCadena

        mov eax, numLectura ; Se regresa el número de lectura
        jmp finSiguiente

    sinMasLecturas: ;Función cuando ya no hay más lecturas
        mov eax, 0

    finSiguiente:
        ret
SiguienteLectura ENDP

GuardarResultados PROC PUBLIC USES ebx ecx edx, letra:DWORD ;Crea resultados.csv en la unidad, reemplazando el anterior, se llama desde el main
    ;Entradas: letra (DWORD) con la letra de la unidad, por la pila
    ;Salidas: EAX = 1 si se guardaron todos los bytes previstos y se cerró el archivo o 0 si algo falló
    mov eax, letra
    call PonerLetraRutas ; Las rutas quedan con la letra de la unidad

    INVOKE CreateFile, OFFSET rutaRes, GENERIC_WRITE, 0, 0, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0
    cmp eax, INVALID_HANDLE_VALUE ; CREATE_ALWAYS reemplaza el resultados.csv anterior
    je guardarMal
    mov handleArchivo, eax ; Se guarda el identificador del archivo

    INVOKE WriteFile, handleArchivo, OFFSET bufSalida, posSalida, OFFSET bytesEscritos, 0
    mov ebx, eax ; EBX = resultado de WriteFile, 0 si falló
    INVOKE CloseHandle, handleArchivo ; El archivo se cierra aunque la escritura haya fallado
    cmp eax, 0 ; Si el resultado es cero el cierre falló
    je guardarMal
    cmp ebx, 0
    je guardarMal

    mov eax, bytesEscritos ; Deben coincidir con los bytes previstos
    cmp eax, posSalida
    jne guardarMal
    mov eax, 1 ; Archivo guardado correctamente
    jmp finGuardar

    guardarMal: ;Función cuando falla la creación, la escritura o el cierre
        mov eax, 0

    finGuardar:
        ret
GuardarResultados ENDP

GuardarHistorial PROC PUBLIC USES ebx esi ;Agrega las filas de la sesión a historial.csv en la computadora, se llama desde el main
    ;Salidas: EAX = 1 si se agregaron todos los bytes previstos o 0 si algo falló
    mov esi, 0 ; ESI = bytes del encabezado que se omiten
    INVOKE GetFileAttributesA, OFFSET rutaHist
    cmp eax, ATRIB_INVALIDO ; Si el historial no existe se escribe también el encabezado
    je abrirHist
    mov esi, LEN_ENC ; Ya existe: se omite el encabezado para no repetirlo

    abrirHist:
        INVOKE CreateFile, OFFSET rutaHist, ACCESO_AGREGAR, 0, 0, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0
        cmp eax, INVALID_HANDLE_VALUE ; OPEN_ALWAYS abre el archivo, o lo crea si no existe
        je histMal
        mov handleArchivo, eax

        mov ebx, posSalida
        sub ebx, esi ; EBX = bytes que se van a escribir
        add esi, OFFSET bufSalida ; ESI = dirección desde donde se escribe
        INVOKE WriteFile, handleArchivo, esi, ebx, OFFSET bytesEscritos, 0
        mov esi, eax ; ESI = resultado de WriteFile, 0 si falló
        INVOKE CloseHandle, handleArchivo ; El archivo se cierra siempre
        cmp eax, 0
        je histMal
        cmp esi, 0
        je histMal
        cmp bytesEscritos, ebx ; Deben coincidir con los bytes previstos
        jne histMal
        mov eax, 1 ; Historial actualizado
        jmp finHist

    histMal: ;Falla al abrir, escribir o cerrar
        mov eax, 0

    finHist:
        ret
GuardarHistorial ENDP

EsperarRetiro PROC PUBLIC USES ecx, letra:DWORD ;Mantiene el estado actual hasta que se retira la unidad, se llama desde el main
    ;Entradas: letra (DWORD) con la letra de la unidad, por la pila
    ;Registros modificados: EAX (USES conserva ECX)
    cicloRetiro: ;Cada vuelta revisa si la unidad sigue conectada
        mov eax, PERIODO_MS
        call Delay
        INVOKE GetLogicalDrives ; EAX = máscara de unidades
        mov ecx, letra
        sub ecx, 'A' ; Índice del bit de la unidad
        shr eax, cl ; Ese bit queda en la posición 0
        test eax, 1
        jnz cicloRetiro ; Mientras el bit sea 1 la memoria sigue conectada

    INVOKE GetLogicalDrives
    mov mascaraAnterior, eax ; Unidades que existen después del retiro
    ret
EsperarRetiro ENDP

END