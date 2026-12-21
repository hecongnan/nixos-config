{ pkgs, flclash }:
pkgs.runCommand "flclash-native-library-loading"
{
  nativeBuildInputs = [ pkgs.stdenv.cc ];
}
  ''
    test -x ${flclash}/opt/FlClash/FlClashHelperService
    grep -Fx 'Exec=${flclash}/bin/FlClash %U' ${flclash}/share/applications/FlClash.desktop
    test ! -e ${flclash}/share/applications/com.follow.clash.desktop
    # 0.9.7 loads libnative.so instead of librust_api.so. Use the basename
    # so the test still exercises the wrapper's search path.
    export FLCLASH_TEST_LIBRARY=librust_api.so
    if test -f ${flclash}/opt/FlClash/lib/libnative.so; then
      export FLCLASH_TEST_LIBRARY=libnative.so
    fi
    test -f "${flclash}/opt/FlClash/lib/$FLCLASH_TEST_LIBRARY"
    cat > check-loader.c <<'EOF'
    #define _GNU_SOURCE
    #include <dlfcn.h>
    #include <errno.h>
    #include <stdio.h>
    #include <stdlib.h>
    #include <string.h>

    __attribute__((constructor)) static void check_loader(void) {
        /* Skip the wrapper's shell; inspect the actual application environment. */
        if (strcmp(program_invocation_short_name, "FlClash") != 0) return;
        void *library = dlopen(getenv("FLCLASH_TEST_LIBRARY"), RTLD_NOW);
        if (!library) {
            fprintf(stderr, "FlClash native library: %s\n", dlerror());
            _Exit(1);
        }
        dlclose(library);
        _Exit(0);
    }
    EOF
    cc -shared -fPIC check-loader.c -ldl -o check-loader.so
    # Run the real wrapper, without needing a display or entering the UI.
    LD_PRELOAD="$PWD/check-loader.so" ${flclash}/bin/FlClash
    touch "$out"
  ''
