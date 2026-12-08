import Lake
open Lake DSL

package LeanTop where
  version := v!"0.1.0"
  testDriverArgs := #[(__dir__ / "tests" / "terminal.py").toString]

input_file platformSource where
  path := "native/platform.c"
  text := true

target platformObject pkg : System.FilePath := do
  let source ← platformSource.fetch
  buildO (pkg.buildDir / "native" / "platform.o") source #["-I", (← getLeanIncludeDir).toString]
    #["-std=c11", "-O2", "-Wall", "-Wextra", "-fPIC"] ((← IO.getEnv "CC").getD "cc") (getLeanTrace)

lean_lib LeanTop where
  moreLinkObjs := #[platformObject]

@[default_target]
lean_exe leantop where
  root := `Main

@[test_driver]
lean_exe leantopTests where
  root := `Tests
  needs := #[leantop]
