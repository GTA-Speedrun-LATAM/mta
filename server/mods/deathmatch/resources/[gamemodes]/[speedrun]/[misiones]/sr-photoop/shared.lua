SPO = {
    gxt = "SYN1",
    respect = 15,
    -- Tecla 9 de salto entre secciones y HUD de debug interno. En produccion queda
    -- apagado: los jugadores prueban la mision completa, sin skips. Solo activar
    -- en pruebas locales. No tiene relacion con la rotacion (DEF.test = false).
    debug = false,
    -- Modelos fijos de MTA. El SCM no usa IDs de ped.ide para los actores de la
    -- mision: `load_special_character N 'NOMBRE'` carga el personaje en un slot
    -- destino arbitrario (N), asi que la identidad es el NOMBRE. En MTA esos
    -- personajes tienen ID fijo (wiki Character Skins, pagina 290-312):
    --   rose 290 | paul 291 | cesar 292 | ogloc 293 | wuzimu 294 | torino 295
    --   jizzy 296 | maddogg 297 | cat 298 | claude 299 | ryder2 300 | ...
    --   emmet 302 | ... | tbone 307
    -- Mapeo: CESAR->292, RYDER->300 (ryder2), TBONE->307, TORINO->295,
    -- JIZZY->296. (273 era "mediatr": el reportero, no T-Bone.)
    models = {
        cesar = 292, ryder = 300, tbone = 307, toreno = 295, jizzy = 296,
        balla = 102, mujer = 237,
        savanna = 567, pcj600 = 510, picador = 600, zr350 = 477,
        washington = 421, broadway = 575, walton = 478,
    },
    -- Grabaciones de auto del SCM (190..194 y 197/198). 191 va a 0.6 de velocidad
    -- (set_playback_speed 0.6); el resto corre a velocidad nativa (1.0).
    playback = { loadTimeout = 15000, playbackTimeout = 120000 },

    -- Llamada de Cesar en el garaje de Doherty (SYN1_3538).
    intro = {
        player = {-2030.3121, 148.0136, 27.8359, 293.7756},
        camera = {
            from = {-2024.4692, 136.6788, 39.4814},
            fromTarget = {-2025.1348, 137.4221, 39.5473},
            to = {-2030.3987, 144.5236, 29.1601},
            toTarget = {-2030.7972, 145.4357, 29.0639},
            duration = 3500,
        },
    },

    -- Cesar esperando junto a su Savanna en Flint County (SYN1_148).
    cesar = {-51.6293, -430.562, 0.5721, 154.672},
    cesarCar = {-54.0, -432.0, 1.0, 259.0, color1 = 3, color2 = 3, plate = "_LVA4L__"},

    -- Punto de encuentro y techo del mirador (SYN1_1424 / SYN1_8499).
    vantage = {
        marker = {-2163.4893, -2404.1592, 29.6172, markerSize = 4.0},
        roof = {-2171.1733, -2422.8206, 33.2969, markerSize = 1.2},
        cesarCarPark = {-2160.0603, -2409.6306, 29.6172, 191.1948},
        -- Escalera al techo (secuencia 385@ del SCM, task_go_straight_to_coord walk).
        stairs = {
            {-2160.5149, -2413.4492, 29.625}, {-2162.4524, -2414.2295, 29.6328},
            {-2165.8843, -2411.8853, 31.625}, {-2168.9573, -2409.1177, 33.618},
            {-2170.8401, -2414.2397, 33.2969}, {-2167.7407, -2416.9531, 33.2969},
            {-2168.3616, -2419.4397, 33.2969},
        },
    },

    roof = {
        -- Truco R*: PCJ-600 invisible y congelada + attach_char_to_bike para fijar
        -- la pose de CJ en el borde del techo. PERO attachElements sobre un
        -- PLAYER en MTA rompe el ped client-side (arma en 0, controles muertos:
        -- confirmado en juego 14-11). "freeze" es el modo default: CJ congelado
        -- en el borde con aim/fire de la camara (43) habilitados.
        poseMode = "freeze",
        poseBike = {-2171.1733, -2422.8206, 33.2969, 141.2754, offset = {-0.2, 0.5, 0.0}, rotZ = 90.0},
        -- attach_char_to_bike del SCM: PCJ con heading 141.2754 y Facing.Left,
        -- o sea CJ mira 90 grados a la izquierda de la moto (231.2754). El cono
        -- de 110 grados cubre el muelle, que queda a ~193 desde el techo.
        -- Sin esto CJ conserva el heading con el que venia manejando.
        poseHeading = 231.2754,
        -- get_camera_fov < 20.0 y heading del objetivo (SYN1_9430).
        fovThreshold = 20.0,
        -- Rango de heading RECHAZADO, no una ventana de tiempo: con el heading
        -- dentro de [120, 240] el SCM imprime SYN1_10 y la foto no cuenta
        -- (goto_if_false salta al print cuando el OR ">240 o <120" es falso).
        -- El mirador queda al norte de la ruta, asi que ese rango es el
        -- objetivo de espaldas: se puede fotografiar apenas baja del auto
        -- (primer tramo, ~68-86) o de frente, no cuando camina al sur.
        headingReject = {120.0, 240.0},
        -- SYN1_498 (Ryder): playback 190 arranca 8 s despues del setup, dialogo a 10 s.
        ryderDelayMs = 8000,
        roofIntroDialogueMs = 10000,
    },

    -- Los cuatro objetivos a fotografiar (SYN1_498 / 733 / 1218 / 934).
    -- Las Z de rutas son Z de script; el runtime aplica la conversion ped (+1.0).
    targets = {
        {
            key = "ryder", ped = 300, vehicle = 600, plate = "_SHERM__", color = 84,
            pos = {-2120.3997, -2448.4578, 29.4688, 137.4828},
            passenger = {model = 102, seat = 1},
            recording = 190, speed = 1.0,
            route = {
                {-2151.4746, -2442.0647, 29.6328}, {-2157.3882, -2441.6162, 29.625},
                {-2162.4712, -2444.5745, 29.625}, {-2167.3086, -2451.8782, 29.625},
                {-2166.5168, -2456.9656, 29.625}, {-2160.4199, -2461.468, 29.6328},
            },
        },
        {
            key = "tbone", ped = 273, vehicle = 477, plate = nil, color = 84,
            pos = {-2141.4009, -2481.5747, 29.4688, 317.093},
            recording = 191, speed = 0.6,
            route = {
                {-2156.6895, -2441.7119, 29.625}, {-2161.1423, -2444.1865, 29.625},
                {-2165.8298, -2449.4763, 29.625}, {-2167.1379, -2454.5098, 29.6328},
                {-2164.0945, -2458.8633, 29.625}, {-2161.3364, -2460.5225, 29.6328},
            },
        },
        {
            key = "toreno", ped = 295, vehicle = 421, plate = "_OMEGA__", color = 84,
            pos = {-2214.2754, -2475.1125, 29.4688, 232.2762},
            recording = 192, speed = 1.0,
            route = {
                {-2176.855, -2453.5398, 29.4688}, {-2172.5171, -2453.8345, 29.625},
                {-2169.3833, -2456.0796, 29.625}, {-2162.8123, -2459.8394, 29.6328},
            },
        },
        {
            key = "jizzy", ped = 296, vehicle = 575, plate = "HO_2_HO_",
            color1 = 123, color2 = 5,
            pos = {-2141.4009, -2481.5747, 29.4688, 317.093},
            passenger = {model = 237, seat = 1},
            -- Auto de apoyo del SCM (create_car 478); queda estacionado en el muelle.
            extraVehicle = {model = 478, pos = {-2235.7273, -2572.8728, 30.9296, 44.9335}},
            recording = 193, departureRecording = 194, speed = 1.0,
            -- SYN1_11750: la secuencia de Jizzy es go_to wp1, task_stand_still
            -- 1500 y recien despues wp2..wp4. Esa pausa es la ventana de foto
            -- (el resto del recorrido lo hace mirando al sur, rango rechazado).
            -- El playback 194 arranca ahi mismo (get_sequence_progress == 1).
            pauseMs = 1500,
            route = {
                {-2173.3906, -2445.9854, 29.4688}, {-2170.468, -2449.1865, 29.4688},
                {-2167.9741, -2454.9741, 29.625}, {-2163.5393, -2458.7529, 29.625},
            },
        },
    },

    -- Audio de mision: pares {id, subtitulo GXT} derivados del SCM
    -- (array 272@(334@,60i) + labels 152@(334@,60s), lineas 221104-221139).
    audio = {
        -- Llamada telefonica del intro: la linea 1 no trae subtitulo en el SCM.
        intro = {
            {25304}, {25305, "MCES10A"}, {25306, "MCES10B"}, {25307, "MCES10C"},
            {25308, "MCES10D"}, {25309, "MCES10E"}, {25310, "MCES10F"},
            {25311, "MCES10G"}, {25312, "MCES10H"}, {10401, "MCES10J"},
        },
        -- En camino al mirador con Cesar (147@=3/4; SCM: +3500 ms y +1000 ms).
        drive = {delayMs = 3500, lines = {{38808, "SYN1_FC"}, {38809, "SYN1_FD"}}},
        -- Arranque del techo (334@=17 a los 10 s).
        roofIntro = {{38810, "SYN1_IA"}},
        -- Comentario de Cesar/J CJ tras cada foto (337@==2 de cada fase: 27/30/39/29).
        comments = {
            {38842, "SYN1_ZK"}, -- despues de Ryder
            {38845, "SYN1_ZN"}, -- despues de T-Bone
            {38851, "SYN1_ZW"}, -- despues de Toreno
            {38844, "SYN1_ZM"}, -- despues de Jizzy (arranca el outro)
        },
        -- Escena del muelle (334@=50/51/52).
        outro = {{38835, "SYN1_YH"}, {38836, "SYN1_YJ"}, {38837, "SYN1_YK"}},
    },

    -- Escena final del muelle (SYN1_12744..14536): cortes de camara y tiempos del SCM.
    outro = {
        stairsTopCesar = {-2169.0303, -2409.3274, 33.618, 232.4401},
        stairsTopPlayer = {-2170.2451, -2410.9556, 33.2969, 322.3848},
        stairsBottom = {-2161.8145, -2414.8108, 29.625},
        stairCamera = {pos = {-2161.7197, -2411.5823, 31.9003},
                       target = {-2162.6575, -2411.3965, 32.193}},
        stairRoute = {
            {x = -2169.0303, y = -2409.3274, z = 33.618, movement = "walk"},
            {x = -2165.3877, y = -2411.7463, z = 31.625, movement = "walk"},
            {x = -2161.8145, y = -2414.8108, z = 29.625, movement = "run"},
        },
        stairWaitMs = 4500,
        gasCamera = {pos = {-2152.2551, -2416.0493, 30.2724},
                     target = {-2153.1738, -2415.7009, 30.4581}},
        gasTrack = {-2152.8691, -2416.8384, 30.285}, -- +1000 ms, interpolacion
        pierCamera = {pos = {-2267.2942, -2565.4023, 31.7381},
                      target = {-2266.4109, -2564.99, 31.9617}}, -- +6000 ms, jump cut
        pierCameraA = {pos = {-2241.5188, -2568.281, 32.2372},
                       target = {-2242.2859, -2567.6418, 32.2906}},
        pierCameraB = {pos = {-2243.2078, -2568.7312, 32.6032},
                       target = {-2243.9453, -2568.0559, 32.605}},
        recording197 = 197, recording198 = 198,
        shuffleDelayMs = 2000, -- tras terminar 197: Cesar pasa al asiento del conductor
        lineDelayMs = 1000,
        finalWaitMs = 3000,    -- tras terminar 198: borrar auto/actor y pasar
    },
}
