from __future__ import annotations

import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[1]
SCRIPT = SCRIPTS / "bundle_scripts.py"


def load_module():
    spec = importlib.util.spec_from_file_location("bundle_scripts", SCRIPT)
    module = importlib.util.module_from_spec(spec)
    sys.modules["bundle_scripts"] = module  # dataclasses resuelven por módulo
    spec.loader.exec_module(module)
    return module


META_TWO_CLIENT = """<meta>
    <script src="a.lua" type="client"></script>
    <script src="b.lua" type="client"></script>
    <script src="s.lua" type="server"></script>
    <info name="res" type="script"></info>
</meta>
"""

META_ONE_CLIENT = """<meta>
    <script src="a.lua" type="client"></script>
    <script src="s.lua" type="server"></script>
</meta>
"""

META_SHARED = """<meta>
    <script src="shared.lua" type="shared"></script>
    <script src="a.lua" type="client"></script>
</meta>
"""

META_CACHE_FALSE = """<meta>
    <script src="a.lua" type="client" cache="false"></script>
    <script src="b.lua" type="client"></script>
</meta>
"""

META_MULTILINE = """<meta>
    <script
        src="a.lua"
        type="client"></script>
    <script src="b.lua" type="client"></script>
</meta>
"""


class ResourceFactory:
    """Crea un resource de prueba con meta y scripts."""

    def __init__(self, root: Path) -> None:
        self.root = root

    def make(self, name: str, meta: str, files: dict[str, str]) -> Path:
        directory = self.root / name
        directory.mkdir(parents=True)
        (directory / "meta.xml").write_text(meta, encoding="utf-8")
        for rel, body in files.items():
            path = directory / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(body, encoding="utf-8")
        return directory


class PlanTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()
        self.tmp = tempfile.TemporaryDirectory(prefix="bundle-test-")
        self.addCleanup(self.tmp.cleanup)
        self.factory = ResourceFactory(Path(self.tmp.name))

    def test_single_client_script_is_skipped(self) -> None:
        directory = self.factory.make("solo", META_ONE_CLIENT, {"a.lua": "--", "s.lua": "--"})

        self.assertIsNone(self.module.plan_resource(directory))

    def test_two_client_scripts_are_bundled_in_meta_order(self) -> None:
        directory = self.factory.make(
            "dos", META_TWO_CLIENT, {"a.lua": "-- a", "b.lua": "-- b", "s.lua": "-- s"}
        )

        plan = self.module.plan_resource(directory)

        self.assertIsNotNone(plan)
        self.assertEqual(plan.sources, ["a.lua", "b.lua"])
        self.assertEqual(plan.shared, [])
        self.assertFalse(plan.cache_false)

    def test_shared_script_goes_to_both(self) -> None:
        directory = self.factory.make(
            "misto", META_SHARED, {"shared.lua": "-- s", "a.lua": "-- a"}
        )

        plan = self.module.plan_resource(directory)

        self.assertEqual(plan.sources, ["shared.lua", "a.lua"])
        self.assertEqual(plan.shared, ["shared.lua"])

    def test_cache_false_propagates(self) -> None:
        directory = self.factory.make(
            "cache", META_CACHE_FALSE, {"a.lua": "-- a", "b.lua": "-- b"}
        )

        plan = self.module.plan_resource(directory)

        self.assertTrue(plan.cache_false)

    def test_skip_resources_are_never_bundled(self) -> None:
        directory = self.factory.make(
            "resourcemanager", META_TWO_CLIENT, {"a.lua": "--", "b.lua": "--", "s.lua": "--"}
        )

        self.assertIsNone(self.module.plan_resource(directory))


class BundleTextTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()
        self.tmp = tempfile.TemporaryDirectory(prefix="bundle-test-")
        self.addCleanup(self.tmp.cleanup)
        self.factory = ResourceFactory(Path(self.tmp.name))

    def test_each_source_is_wrapped_in_a_function_with_marker(self) -> None:
        directory = self.factory.make(
            "wrap", META_TWO_CLIENT, {"a.lua": "print('a')", "b.lua": "print('b')", "s.lua": "--"}
        )
        plan = self.module.plan_resource(directory)

        text = self.module.render_bundle(plan)

        self.assertIn("-- #src: a.lua", text)
        self.assertIn("-- #src: b.lua", text)
        self.assertIn("local function __srcload_1(...)\nprint('a')\nend", text)
        self.assertIn("__srcload_1(...)", text)
        self.assertLess(text.index("a.lua"), text.index("b.lua"))

    def test_rewrite_meta_removes_client_scripts_and_inserts_bundle(self) -> None:
        directory = self.factory.make(
            "meta", META_TWO_CLIENT, {"a.lua": "--", "b.lua": "--", "s.lua": "--"}
        )
        plan = self.module.plan_resource(directory)

        result = self.module.rewrite_meta((directory / "meta.xml").read_text(), plan)

        self.assertEqual(result.count('type="client"'), 1)
        self.assertIn('src="compiled/client_bundle.lua"', result)
        self.assertIn('<script src="s.lua" type="server"></script>', result)
        self.assertNotIn('src="a.lua"', result)

    def test_rewrite_meta_keeps_cache_false(self) -> None:
        directory = self.factory.make(
            "cache2", META_CACHE_FALSE, {"a.lua": "--", "b.lua": "--"}
        )
        plan = self.module.plan_resource(directory)

        result = self.module.rewrite_meta((directory / "meta.xml").read_text(), plan)

        self.assertIn('cache="false"', result)

    def test_rewrite_meta_turns_shared_into_server(self) -> None:
        directory = self.factory.make(
            "shared2", META_SHARED, {"shared.lua": "--", "a.lua": "--"}
        )
        plan = self.module.plan_resource(directory)

        result = self.module.rewrite_meta((directory / "meta.xml").read_text(), plan)

        self.assertIn('<script src="shared.lua" type="server"></script>', result)
        self.assertNotIn('type="shared"', result)

    def test_rewrite_meta_raises_when_tag_count_mismatches(self) -> None:
        directory = self.factory.make(
            "multi", META_MULTILINE, {"a.lua": "--", "b.lua": "--"}
        )
        plan = self.module.plan_resource(directory)

        with self.assertRaises(self.module.BundleError):
            self.module.rewrite_meta((directory / "meta.xml").read_text(), plan)


class TransformTreeTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()
        self.tmp = tempfile.TemporaryDirectory(prefix="bundle-tree-")
        self.addCleanup(self.tmp.cleanup)
        base = Path(self.tmp.name)
        self.source = base / "server"
        self.resources = self.source / "mods/deathmatch/resources"
        self.factory = ResourceFactory(self.resources)
        self.factory.make("[gameplay]/dos", META_TWO_CLIENT, {"a.lua": "-- a", "b.lua": "-- b", "s.lua": "--"})
        self.factory.make("[gameplay]/solo", META_ONE_CLIENT, {"a.lua": "--", "s.lua": "--"})
        self.out = base / "out"

    def test_transform_copies_tree_and_bundles_only_eligible(self) -> None:
        report = self.module.transform_tree(
            self.source, self.out, compile=False, compiler=None
        )

        bundled = self.out / "mods/deathmatch/resources/[gameplay]/dos/compiled/client_bundle.lua"
        solo_meta = self.out / "mods/deathmatch/resources/[gameplay]/solo/meta.xml"
        dos_meta = self.out / "mods/deathmatch/resources/[gameplay]/dos/meta.xml"
        self.assertTrue(bundled.is_file())
        self.assertEqual(report["bundled"], ["dos"])
        self.assertEqual(dos_meta.read_text().count('type="client"'), 1)
        self.assertEqual(solo_meta.read_text().count('type="client"'), 1)
        self.assertIn("-- #src: a.lua", bundled.read_text())

    def test_report_counts_client_files_before_and_after(self) -> None:
        # 2 scripts de cliente + 1 <file> => el cliente baja 3 archivos; con el
        # bundle baja 2 (el bundle + el file).
        meta = """<meta>
            <script src="a.lua" type="client"></script>
            <script src="b.lua" type="client"></script>
            <file src="img.png"></file>
        </meta>
        """
        resource = self.factory.make("[gameplay]/confile", meta, {"a.lua": "--", "b.lua": "--"})
        (resource / "img.png").write_bytes(b"png")

        report = self.module.transform_tree(self.source, self.out, compile=False, compiler=None)

        # dos: 2 scripts | solo: 1 script | confile: 2 scripts + 1 file
        self.assertEqual(report["client_files_before"], 2 + 1 + 3)
        # dos: bundle | solo: 1 script (sin cambios) | confile: bundle + file
        self.assertEqual(report["client_files_after"], 1 + 1 + 2)
        self.assertEqual(report["per_resource"]["confile"], [3, 2])

    def test_transform_is_deterministic(self) -> None:
        self.module.transform_tree(self.source, self.out, compile=False, compiler=None)
        first = (self.out / "mods/deathmatch/resources/[gameplay]/dos/compiled/client_bundle.lua").read_bytes()

        second_out = Path(self.tmp.name) / "out2"
        self.module.transform_tree(self.source, second_out, compile=False, compiler=None)
        second = (second_out / "mods/deathmatch/resources/[gameplay]/dos/compiled/client_bundle.lua").read_bytes()

        self.assertEqual(first, second)


if __name__ == "__main__":
    unittest.main()

REAL_COMPILER = SCRIPTS / "bin/luac_mta"


class CompileTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()
        self.tmp = tempfile.TemporaryDirectory(prefix="bundle-compile-")
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        self.target = self.base / "out/client_bundle.lua"
        self.cache = self.base / "cache"

    def _fake_compiler(self, body: str) -> Path:
        compiler = self.base / "fake_luac"
        compiler.write_text("#!/bin/sh\n" + body + "\n", encoding="utf-8")
        compiler.chmod(0o755)
        return compiler

    def test_compile_fails_loudly_when_compiler_missing(self) -> None:
        with self.assertRaises(self.module.BundleError) as ctx:
            self.module.compile_file(
                "print(1)\n",
                self.target,
                compiler=self.base / "no-existe/luac_mta",
            )
        self.assertIn("luac_mta", str(ctx.exception))

    def test_compile_fails_when_compiler_returns_error(self) -> None:
        compiler = self._fake_compiler("echo boom >&2; exit 3")

        with self.assertRaises(self.module.BundleError) as ctx:
            self.module.compile_file("print(1)\n", self.target, compiler=compiler)
        self.assertIn("boom", str(ctx.exception))

    def test_compile_uses_cache_when_source_hash_matches(self) -> None:
        # El compilador falla a partir de la segunda invocación: si el cache
        # funciona, la segunda compilación no lo llama.
        marker = self.base / "called"
        compiler = self._fake_compiler(
            f'if [ -f {marker} ]; then exit 1; fi; touch {marker}; printf "BYTECODE" > "$3"'
        )
        self.module.compile_file("print(1)\n", self.target, compiler=compiler, cache_dir=self.cache)
        self.assertEqual(self.target.read_bytes(), b"BYTECODE")

        self.target.unlink()
        self.module.compile_file("print(1)\n", self.target, compiler=compiler, cache_dir=self.cache)
        self.assertEqual(self.target.read_bytes(), b"BYTECODE")

    @unittest.skipUnless(REAL_COMPILER.is_file(), "falta scripts/bin/luac_mta")
    def test_real_compiler_outputs_obfuscated_bytecode(self) -> None:
        self.module.compile_file(
            "local function f() return 'hola' end\n_f = f\n",
            self.target,
            compiler=REAL_COMPILER,
            level=3,
        )
        data = self.target.read_bytes()
        self.assertEqual(data[:4], b"\x1cMvb", "no es la salida ofuscada de luac_mta")
        self.assertNotIn(b"local function", data)

    @unittest.skipUnless(REAL_COMPILER.is_file(), "falta scripts/bin/luac_mta")
    def test_bundle_with_top_level_return_compiles(self) -> None:
        text = "-- #src: x.lua\ndo\nreturn 1\nend\n"

        self.module.compile_file(text, self.target, compiler=REAL_COMPILER)

        self.assertTrue(self.target.is_file())


class CompileLevelTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()
        self.tmp = tempfile.TemporaryDirectory(prefix="bundle-level-")
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        self.target = self.base / "out/bundle.lua"
        self.counter = self.base / "runs"
        self.compiler = self.base / "fake_luac"
        self.compiler.write_text(
            f'#!/bin/sh\necho x >> {self.counter}\nprintf "OK" > "$3"\n',
            encoding="utf-8",
        )
        self.compiler.chmod(0o755)

    def test_level_changes_cache_key(self) -> None:
        self.module.compile_file("print(1)\n", self.target, compiler=self.compiler, cache_dir=self.base / "c", level="s")
        self.module.compile_file("print(1)\n", self.target, compiler=self.compiler, cache_dir=self.base / "c", level=3)

        self.assertEqual(len(self.counter.read_text().split()), 2)

    @unittest.skipUnless(REAL_COMPILER.is_file(), "falta scripts/bin/luac_mta")
    def test_level_s_outputs_plain_bytecode(self) -> None:
        self.module.compile_file(
            "local function f() return 1 end\n_f = f\n",
            self.target,
            compiler=REAL_COMPILER,
            level="s",
        )

        self.assertEqual(self.target.read_bytes()[:4], b"\x1bLua")

    @unittest.skipUnless(REAL_COMPILER.is_file(), "falta scripts/bin/luac_mta")
    def test_level_3_outputs_obfuscated(self) -> None:
        self.module.compile_file(
            "local function f() return 1 end\n_f = f\n",
            self.target,
            compiler=REAL_COMPILER,
            level=3,
        )

        self.assertEqual(self.target.read_bytes()[:4], b"\x1cMvb")


class ObfuscationDefaultTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()

    def test_default_is_level_3(self) -> None:
        self.assertEqual(str(self.module.OBFUSCATION_LEVEL), "3")

    def test_adds_missing_min_client_version(self) -> None:
        meta = '<meta>\r\n    <script src="a.lua" type="client"/>\r\n</meta>\r\n'
        out = self.module.require_min_client(meta)
        self.assertIn('<min_mta_version client="1.5.6-9.18728"', out)
        self.assertEqual(out.count("\r\n"), out.count("\n"))

    def test_raises_older_client_and_keeps_server(self) -> None:
        meta = '<meta>\n    <min_mta_version client="1.3.0" server="1.5.8-9.20957" />\n</meta>\n'
        out = self.module.require_min_client(meta)
        self.assertIn('client="1.5.6-9.18728"', out)
        self.assertIn('server="1.5.8-9.20957"', out)
        self.assertEqual(out.count("min_mta_version"), 1)

    def test_declares_min_server(self) -> None:
        out = self.module.require_min_client("<meta></meta>")
        self.assertIn('server="1.3.4-0.00000"', out)
        self.assertEqual(out.count("min_mta_version"), 1)

    def test_adds_client_next_to_server_only(self) -> None:
        out = self.module.require_min_client('<meta><min_mta_version server="1.5.8-9.20957"/></meta>')
        self.assertIn('client="1.5.6-9.18728"', out)
        self.assertEqual(out.count("min_mta_version"), 1)

    def test_keeps_newer_client_and_ignores_comments(self) -> None:
        newer = '<meta><min_mta_version client="1.6.0-9.22000" server="1.6.0"/></meta>'
        self.assertEqual(self.module.require_min_client(newer), newer)
        commented = '<meta><!-- <min_mta_version client="1.6.0"/> --></meta>'
        self.assertIn('<min_mta_version client="1.5.6-9.18728"', self.module.require_min_client(commented))


META_WITH_COMMENT = """<meta>
    <!-- <script src="shared/**/*.lua" type="shared" cache="false"></script>
    <script src="client/**/*.lua" type="client" cache="false"></script> -->
    <script src="a.lua" type="client"></script>
    <script src="b.lua" type="client"></script>
</meta>
"""


class CommentedMetaTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()
        self.tmp = tempfile.TemporaryDirectory(prefix="bundle-comment-")
        self.addCleanup(self.tmp.cleanup)
        self.factory = ResourceFactory(Path(self.tmp.name))

    def test_commented_scripts_are_ignored(self) -> None:
        directory = self.factory.make(
            "comentado", META_WITH_COMMENT, {"a.lua": "-- a", "b.lua": "-- b"}
        )

        plan = self.module.plan_resource(directory)

        self.assertIsNotNone(plan)
        self.assertEqual(plan.sources, ["a.lua", "b.lua"])

    def test_rewrite_keeps_the_comment_block(self) -> None:
        directory = self.factory.make(
            "comentado2", META_WITH_COMMENT, {"a.lua": "-- a", "b.lua": "-- b"}
        )
        plan = self.module.plan_resource(directory)

        result = self.module.rewrite_meta((directory / "meta.xml").read_text(), plan)

        self.assertIn('src="shared/**/*.lua"', result)
        self.assertEqual(result.count('type="client"'), 2)  # comentario + bundle


class SizeLimitTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()
        self.tmp = tempfile.TemporaryDirectory(prefix="bundle-size-")
        self.addCleanup(self.tmp.cleanup)
        base = Path(self.tmp.name)
        self.source = base / "server"
        self.resources = self.source / "mods/deathmatch/resources"
        self.factory = ResourceFactory(self.resources)
        self.factory.make(
            "[gameplay]/grande",
            META_TWO_CLIENT,
            {"a.lua": "-- a\n" * 400, "b.lua": "-- b\n" * 400, "s.lua": "--"},
        )
        self.out = base / "out"

    def test_bundle_above_limit_is_skipped(self) -> None:
        original = self.module.MAX_BUNDLE_BYTES
        self.module.MAX_BUNDLE_BYTES = 512
        self.addCleanup(setattr, self.module, "MAX_BUNDLE_BYTES", original)

        report = self.module.transform_tree(self.source, self.out, compile=False, compiler=None)

        self.assertEqual(report["bundled"], [])
        self.assertIn("grande", report["skipped"])
        meta = self.out / "mods/deathmatch/resources/[gameplay]/grande/meta.xml"
        self.assertEqual(meta.read_text().count('type="client"'), 2)


META_DUPLICADO = """<meta>
    <script src="common.lua" type="server"></script>
    <script src="otro.lua" type="server"></script>
    <script src="common.lua" type="client"></script>
    <script src="b.lua" type="client"></script>
</meta>
"""

META_SHARED_Y_SERVER = """<meta>
    <script src="common.lua" type="server"></script>
    <script src="common.lua" type="shared"></script>
    <script src="b.lua" type="client"></script>
</meta>
"""


class DuplicateDeclarationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()
        self.tmp = tempfile.TemporaryDirectory(prefix="bundle-dup-")
        self.addCleanup(self.tmp.cleanup)
        self.factory = ResourceFactory(Path(self.tmp.name))

    def test_server_declaration_survives_client_removal(self) -> None:
        """Un archivo declarado server+client: el server no se puede borrar."""
        directory = self.factory.make(
            "dup", META_DUPLICADO, {"common.lua": "-- c", "otro.lua": "-- o", "b.lua": "-- b"}
        )
        plan = self.module.plan_resource(directory)

        result = self.module.rewrite_meta((directory / "meta.xml").read_text(), plan)

        self.assertIn('<script src="common.lua" type="server"></script>', result)
        self.assertIn('<script src="otro.lua" type="server"></script>', result)
        self.assertNotIn('src="common.lua" type="client"', result)
        self.assertEqual(result.count('type="client"'), 1)

    def test_shared_already_on_server_is_not_duplicated(self) -> None:
        """Si el shared ya existe como server, no se duplica en el server."""
        directory = self.factory.make(
            "dup2", META_SHARED_Y_SERVER, {"common.lua": "-- c", "b.lua": "-- b"}
        )
        plan = self.module.plan_resource(directory)

        result = self.module.rewrite_meta((directory / "meta.xml").read_text(), plan)

        self.assertEqual(result.count('<script src="common.lua" type="server">'), 1)

    def test_server_scripts_are_never_dropped(self) -> None:
        """Invariante: todo script de servidor original sigue declarado."""
        directory = self.factory.make(
            "dup3",
            META_DUPLICADO,
            {"common.lua": "-- c", "otro.lua": "-- o", "b.lua": "-- b"},
        )
        plan = self.module.plan_resource(directory)

        result = self.module.rewrite_meta((directory / "meta.xml").read_text(), plan)

        def servers(text: str) -> set[str]:
            return {
                attrs["src"]
                for attrs in self.module.scan_scripts(text)
                if self.module._script_type(attrs) == "server"
            }

        self.assertEqual(
            servers((directory / "meta.xml").read_text()), servers(result)
        )


class CompileFailureTests(unittest.TestCase):
    def setUp(self) -> None:
        self.module = load_module()
        self.tmp = tempfile.TemporaryDirectory(prefix="bundle-fail-")
        self.addCleanup(self.tmp.cleanup)
        base = Path(self.tmp.name)
        self.source = base / "server"
        self.factory = ResourceFactory(self.source / "mods/deathmatch/resources")
        self.factory.make("[gameplay]/bueno", META_TWO_CLIENT, {"a.lua": "-- a", "b.lua": "-- b", "s.lua": "--"})
        self.factory.make("[gameplay]/roto", META_TWO_CLIENT, {"a.lua": "-- a", "b.lua": "-- b", "s.lua": "--"})
        self.out = base / "out"
        self.compiler = base / "luac_roto"
        self.compiler.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
        self.compiler.chmod(0o755)

    def test_compile_failure_keeps_original_meta_and_scripts(self) -> None:
        """Si compilar falla, ese resource queda sin bundle y con su meta original."""
        original = self.module.MAX_BUNDLE_BYTES
        self.addCleanup(setattr, self.module, "MAX_BUNDLE_BYTES", original)

        report = self.module.transform_tree(
            self.source,
            self.out,
            compile=True,
            compiler=self.compiler,
            cache_dir=None,
            only={"roto"},
        )

        meta = self.out / "mods/deathmatch/resources/[gameplay]/roto/meta.xml"
        self.assertEqual(meta.read_text().count('type="client"'), 2)
        self.assertFalse(
            (self.out / "mods/deathmatch/resources/[gameplay]/roto/compiled/client_bundle.lua").exists()
        )
        self.assertEqual(report["bundled"], [])
        self.assertIn("roto", report["skipped"])
        self.assertIn("compil", report["skipped"]["roto"].lower())

    def test_missing_compiler_is_fatal(self) -> None:
        with self.assertRaises(self.module.BundleError):
            self.module.transform_tree(
                self.source,
                self.out,
                compile=True,
                compiler=Path(self.tmp.name) / "no-existe",
            )


META_RETURN = """<meta>
    <script src="modulo.lua" type="client"></script>
    <script src="despues.lua" type="client"></script>
</meta>
"""


class TopLevelReturnTests(unittest.TestCase):
    """Un `return` de tope de archivo no debe cortar el resto del bundle."""

    def setUp(self) -> None:
        self.module = load_module()
        self.tmp = tempfile.TemporaryDirectory(prefix="bundle-return-")
        self.addCleanup(self.tmp.cleanup)
        self.factory = ResourceFactory(Path(self.tmp.name))

    def test_source_with_top_level_return_does_not_stop_the_bundle(self) -> None:
        import shutil
        import subprocess

        lua = shutil.which("lua5.1") or shutil.which("luajit")
        if not lua:
            self.skipTest("sin lua5.1/luajit")

        directory = self.factory.make(
            "ret",
            META_RETURN,
            {
                "modulo.lua": "Modulo = {}\nreturn Modulo\n",
                "despues.lua": "Ejecutado = 'si'\n",
            },
        )
        plan = self.module.plan_resource(directory)
        bundle = Path(self.tmp.name) / "bundle.lua"
        bundle.write_text(self.module.render_bundle(plan), encoding="utf-8")

        result = subprocess.run(
            [lua, "-e", f"dofile('{bundle}'); print(Ejecutado or 'no')"],
            capture_output=True,
            text=True,
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "si")
