"""Op census of the shipped .tflite models.

Grounds the conversion work: lists every opcode, flags non-builtin (Flex/custom)
operators, and decodes the embedded TF NodeDefs of Flex ops. Writes
out/op_census.json and prints a summary.
"""

import json

import common

from tensorflow.lite.python import schema_py_generated as schema


def builtin_name_table():
    return {v: k for k, v in vars(schema.BuiltinOperator).items() if isinstance(v, int)}


def census(path):
    model = schema.ModelT.InitFromPackedBuf(memoryview(path.read_bytes()), 0)
    names = builtin_name_table()
    opcodes = []
    for oc in model.operatorCodes:
        code = max(oc.builtinCode, getattr(oc, "deprecatedBuiltinCode", 0))
        custom = oc.customCode.decode() if oc.customCode else None
        opcodes.append({"builtin": names.get(code, code), "custom": custom})

    subgraph = model.subgraphs[0]
    counts, flex_nodes = {}, []
    for op_idx, op in enumerate(subgraph.operators):
        oc = opcodes[op.opcodeIndex]
        label = oc["custom"] or oc["builtin"]
        counts[label] = counts.get(label, 0) + 1
        if oc["custom"]:
            tensors = subgraph.tensors
            flex_nodes.append({
                "op_index": op_idx,
                "custom_code": oc["custom"],
                "inputs": [tensors[i].name.decode() for i in op.inputs if i >= 0],
                "outputs": [tensors[i].name.decode() for i in op.outputs if i >= 0],
                "custom_options_len": 0 if op.customOptions is None else len(op.customOptions),
            })

    return {
        "file": str(path),
        "min_runtime": next((bytes(model.buffers[m.buffer].data).rstrip(b"\x00").decode(errors="replace")
                             for m in (model.metadata or []) if m.name == b"min_runtime_version"), None),
        "op_counts": dict(sorted(counts.items(), key=lambda kv: -kv[1])),
        "non_builtin_nodes": flex_nodes,
        "inputs": [subgraph.tensors[i].name.decode() for i in subgraph.inputs],
        "outputs": [subgraph.tensors[i].name.decode() for i in subgraph.outputs],
    }


def main():
    common.OUT_DIR.mkdir(exist_ok=True)
    report = {p.name: census(p) for p in (common.ORIG_FS2_TFLITE, common.ORIG_HIFIGAN_TFLITE)}
    out = common.OUT_DIR / "op_census.json"
    out.write_text(json.dumps(report, indent=2))
    for name, r in report.items():
        flex = r["non_builtin_nodes"]
        print(f"{name}: {sum(r['op_counts'].values())} ops, min_runtime={r['min_runtime']}, "
              f"non-builtin={len(flex)}")
        for n in flex:
            print(f"  {n['custom_code']} (op {n['op_index']}): {n['inputs']} -> {n['outputs']}")
        print(f"  outputs: {r['outputs']}")
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
