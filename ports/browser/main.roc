platform "derby-browser"
    requires { handle : Str, U32 -> Str }
    exposes []
    packages {}
    provides { "roc_handle": handle_ }
    hosted {}
    targets: {
        inputs_dir: "targets/",
        wasm32: {
            inputs: ["host.wasm", app],
            exports: ["input_alloc", "evaluate", "result_len"],
        },
    }

handle_ : Str, U32 -> Str
handle_ = handle
