-- Vehiculos estacionados del mundo original (seccion `cars` de los IPL de SA).
--
-- Fuente: IPL binarios de San Andreas (`sfe`, `sfn`, `sfse`, `sfw` + `_streamN.ipl`)
-- descompilados a texto. En SA los autos/botes estacionados NO estan en el main.scm
-- (ese solo tiene ~211 `create_car_generator` especiales: escuela de botes, Import/Export,
-- recompensas) ni en los IPL de texto (`maps/**`): ahi la seccion `cars` esta vacia.
--
-- Formato original del IPL: x, y, z, angulo(radianes), modelId, color1, color2, forceSpawn...
-- Aca `rot` ya esta en grados porque `createVehicle` de MTA recibe grados.
-- `source` es el IPL de origen, para poder re-extraer o depurar una entrada.
--
-- Modelos de bote usados: 446 Squalo, 452 Speeder, 453 Reefer,
-- 472 Coastguard, 473 Dinghy, 484 Marquis, 493 Jetmax, 595 Launch.
ParkedVehicles = {
    sets = {
        sf = {
            name = "San Fierro",
            boats = {
                -- sfe: marina / costa este de San Fierro.
                { model = 446, x = -1475.229980, y = 686.390015, z = 0.211560, rot = 0.0000, name = "Squalo", source = "sfe_stream1" },
                { model = 453, x = -1892.180054, y = 1400.290039, z = 0.211560, rot = 94.9998, name = "Reefer", source = "sfe_stream2" },
                { model = 484, x = -1719.540039, y = 1433.339966, z = 0.211560, rot = 355.0000, name = "Marquis", source = "sfe_stream3" },
                { model = 473, x = -1566.680054, y = 1261.969971, z = 0.211560, rot = 269.9998, name = "Dinghy", source = "sfe_stream3" },
                { model = 452, x = -1462.479980, y = 1091.359985, z = 0.211560, rot = 260.0000, name = "Speeder", source = "sfe_stream3" },
                { model = 453, x = -1456.250000, y = 1025.489990, z = 0.211560, rot = 280.0002, name = "Reefer", source = "sfe_stream3" },
                -- sfn: Bayside / costa norte.
                { model = 446, x = -2999.520020, y = 2347.719971, z = 0.100000, rot = 45.9762, name = "Squalo", source = "sfn_stream0" },
                { model = 446, x = -2998.179932, y = 2594.610107, z = 0.100000, rot = 178.2019, name = "Squalo", source = "sfn_stream0" },
                { model = 472, x = -2997.479980, y = 2860.770020, z = 0.100000, rot = 44.5977, name = "Coastguard", source = "sfn_stream0" },
                { model = 446, x = -2618.840088, y = 2160.120117, z = 0.100000, rot = 302.6200, name = "Squalo", source = "sfn_stream0" },
                { model = 484, x = -2392.010010, y = 2305.300049, z = 0.100000, rot = 222.7594, name = "Marquis", source = "sfn_stream1" },
                { model = 484, x = -2319.780029, y = 2297.000000, z = 0.100000, rot = 177.6364, name = "Marquis", source = "sfn_stream1" },
                { model = 473, x = -2607.179932, y = 2990.500000, z = 0.100000, rot = 269.0166, name = "Dinghy", source = "sfn_stream2" },
                -- sfse: bahia / Easter Basin, la costa mas cercana al garaje de Doherty.
                { model = 472, x = -1742.339966, y = -441.028992, z = 0.000000, rot = 181.9998, name = "Coastguard", source = "sfse_stream0" },
                { model = 472, x = -1606.489990, y = -703.229004, z = 0.000000, rot = 91.0000, name = "Coastguard", source = "sfse_stream0" },
                { model = 472, x = -1366.780029, y = -702.106018, z = 0.000000, rot = 91.0000, name = "Coastguard", source = "sfse_stream0" },
                { model = 472, x = -1151.219971, y = -482.606995, z = 0.000000, rot = 149.5002, name = "Coastguard", source = "sfse_stream0" },
                { model = 595, x = -1431.949951, y = 360.545990, z = 0.000000, rot = 268.0002, name = "Launch", source = "sfse_stream2" },
                { model = 472, x = -1166.660034, y = 377.281006, z = 0.000000, rot = 313.0000, name = "Coastguard", source = "sfse_stream2" },
                { model = 472, x = -1113.489990, y = 328.045013, z = 0.000000, rot = 313.0000, name = "Coastguard", source = "sfse_stream2" },
                { model = 453, x = -1644.280029, y = 252.507004, z = 0.000000, rot = 268.0002, name = "Reefer", source = "sfse_stream6" },
                { model = 472, x = -1623.010010, y = -80.056602, z = 0.000000, rot = 134.5001, name = "Coastguard", source = "sfse_stream6" },
                { model = 472, x = -1445.900024, y = 97.304199, z = 0.000000, rot = 313.0000, name = "Coastguard", source = "sfse_stream6" },
                { model = 453, x = -1429.599976, y = 285.683990, z = 0.000000, rot = 268.0002, name = "Reefer", source = "sfse_stream6" },
                { model = 472, x = -1176.520020, y = 62.653099, z = 0.000000, rot = 47.0000, name = "Coastguard", source = "sfse_stream6" },
                { model = 472, x = -1075.199951, y = -207.677002, z = 0.000000, rot = 25.5000, name = "Coastguard", source = "sfse_stream6" },
                -- sfw: costa oeste.
                { model = 452, x = -2824.260010, y = 1384.729980, z = 0.250000, rot = 331.6204, name = "Speeder", source = "sfw_stream0" },
                { model = 484, x = -2793.280029, y = 1440.630005, z = 0.250000, rot = 84.5932, name = "Marquis", source = "sfw_stream0" },
                { model = 453, x = -2602.219971, y = 2077.429932, z = 0.250000, rot = 220.9884, name = "Reefer", source = "sfw_stream0" },
                { model = 484, x = -2246.300049, y = 1486.430054, z = 0.250000, rot = 103.1949, name = "Marquis", source = "sfw_stream1" },
                { model = 484, x = -2147.419922, y = 1458.959961, z = 0.250000, rot = 0.0000, name = "Marquis", source = "sfw_stream1" },
                { model = 484, x = -3026.939941, y = 1120.420044, z = 0.250000, rot = 0.0000, name = "Marquis", source = "sfw_stream2" },
                { model = 453, x = -3014.719971, y = 949.411011, z = 0.250000, rot = 145.8069, name = "Reefer", source = "sfw_stream2" },
                { model = 484, x = -3004.399902, y = 736.963013, z = 0.250000, rot = 123.0816, name = "Marquis", source = "sfw_stream2" },
                { model = 493, x = -2968.199951, y = 497.776001, z = 0.250000, rot = 180.0002, name = "Jetmax", source = "sfw_stream4" },
            },
        },
    },
}