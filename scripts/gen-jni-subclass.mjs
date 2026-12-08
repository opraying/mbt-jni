#!/usr/bin/env node
/**
 * gen-jni-subclass.mjs — Source-driven Java subclass & interface stub generator.
 *
 * Scans MoonBit source files for doc annotations directly above `struct` declarations:
 *   /// @jni_subclass "android/view/View"
 *   /// @jni_implements "android/view/View$OnClickListener"
 *   /// @jni_ctor "(android.content.Context)"
 *   /// @jni_method "@android.webkit.JavascriptInterface public void postMessage(String msg)"
 *   struct CanvasHostView { ... }
 *
 * Outputs per annotated struct:
 *   1. A `StubSpec` file (`<stub-dir>/<Pkg>__<Struct>.stub`) compatible with
 *      `JniTools.StubSpec::parse` and `JniHostGen` bytecode generation.
 *   2. A MoonBit host/dispatch glue file (`<stem>.jni_subclass.mbt`) using
 *      `@JniRuntime.pin_override`, `MemberCell::invoke_new`, and
 *      `register_override_factory` / `replace_override_factory` without
 *      modifying `JniTools/translation-config.toml`.
 *
 * Usage:
 *   node scripts/gen-jni-subclass.mjs <file-or-dir...> [options]
 *
 * Options:
 *   --stub-dir <dir>       Output directory for .stub specs (default: generated/stubs)
 *   --out-dir <dir>        Output directory for .jni_subclass.mbt (default: source file dir)
 *   --class-prefix <pfx>   Internal JVM stub prefix (default: mbt/sub/<pkg>)
 *   --pkg <name>           Explicit package name prefix for stub class/file names
 *   --check                Verify generated files match disk without writing
 *   --dry-run              Print planned writes without modifying files
 *   -h, --help             Show this help message
 */

import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

function usage() {
  console.log(
    `Usage: node scripts/gen-jni-subclass.mjs <file-or-dir...> [options]

Options:
  --stub-dir <dir>       Directory for .stub StubSpec files (default: generated/stubs)
  --out-dir <dir>        Directory for .jni_subclass.mbt files (default: beside input)
  --emit-classes <dir>   Also emit standalone JVM .class files directly into <dir>
  --lib-name <name>      With --emit-classes, emit <clinit> MbtHandler.ensureLoaded(<name>)
  --class-prefix <pfx>   JVM class prefix (default: mbt/sub/<pkg>)
  --pkg <name>           Package name override for stub naming
  --check                Exit non-zero if outputs differ from disk
  --dry-run              Print outputs without writing files
  -h, --help             Show help`,
  );
}

function parseArgs(argv) {
  const opts = {
    inputs: [],
    stubDir: "generated/stubs",
    outDir: null,
    emitClasses: null,
    libName: "",
    classPrefix: null,
    pkg: null,
    check: false,
    dryRun: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "-h" || a === "--help") {
      usage();
      process.exit(0);
    } else if (a === "--stub-dir") {
      opts.stubDir = argv[++i];
    } else if (a === "--out-dir") {
      opts.outDir = argv[++i];
    } else if (a === "--emit-classes") {
      opts.emitClasses = argv[++i];
    } else if (a === "--lib-name") {
      opts.libName = argv[++i] || "";
    } else if (a === "--class-prefix") {
      opts.classPrefix = argv[++i];
    } else if (a === "--pkg") {
      opts.pkg = argv[++i];
    } else if (a === "--check") {
      opts.check = true;
    } else if (a === "--dry-run") {
      opts.dryRun = true;
    } else if (a.startsWith("-")) {
      throw new Error(`Unknown option: ${a}`);
    } else {
      opts.inputs.push(a);
    }
  }
  if (opts.inputs.length === 0) {
    throw new Error("Missing input file or directory");
  }
  return opts;
}

function toSnakeCase(name) {
  const out = [];
  for (let i = 0; i < name.length; i++) {
    const ch = name[i];
    if (ch >= "A" && ch <= "Z") {
      if (i > 0 && name[i - 1] >= "a" && name[i - 1] <= "z") {
        out.push("_");
      }
      out.push(ch.toLowerCase());
    } else {
      out.push(ch);
    }
  }
  return out.join("");
}

function toInternalClass(raw) {
  let s = raw.trim().replace(/^"+|"+$/g, "");
  if (s.startsWith("L") && s.endsWith(";") && s.length > 2) {
    s = s.slice(1, -1);
  }
  return s.replace(/\./g, "/");
}

function normAnnotationDesc(raw) {
  let s = raw.trim().replace(/^@/, "");
  s = s.replace(/\./g, "/");
  if (s.startsWith("L") && s.endsWith(";")) return s;
  return `L${s};`;
}

function javaTypeToDesc(raw) {
  let s = raw.trim().replace(/<[^<>]*>/g, "");
  let arr = "";
  while (s.endsWith("[]")) {
    arr += "[";
    s = s.slice(0, -2).trim();
  }
  const map = {
    void: "V",
    boolean: "Z",
    byte: "B",
    char: "C",
    short: "S",
    int: "I",
    long: "J",
    float: "F",
    double: "D",
    String: "Ljava/lang/String;",
    CharSequence: "Ljava/lang/CharSequence;",
    Object: "Ljava/lang/Object;",
  };
  if (map[s]) return arr + map[s];
  if (s.startsWith("L") && s.endsWith(";")) return arr + s.replace(/\./g, "/");
  if (/^[ZBCSIJFDV]$/.test(s) || s.startsWith("[")) return arr + s;
  return `${arr}L${s.replace(/\./g, "/")};`;
}

function splitTopCommas(text) {
  const out = [];
  let depth = 0;
  let cur = "";
  for (const ch of text) {
    if (ch === "<") depth++;
    else if (ch === ">") depth = Math.max(0, depth - 1);
    if (ch === "," && depth === 0) {
      if (cur.trim()) out.push(cur.trim());
      cur = "";
    } else {
      cur += ch;
    }
  }
  if (cur.trim()) out.push(cur.trim());
  return out;
}

function parseCtorSpec(raw) {
  let s = raw.trim();
  if (/^\([^)]*\)V$/.test(s)) return s;
  if (!s.startsWith("(") || !s.includes(")")) {
    throw new Error(`Invalid @jni_ctor spec: "${raw}"`);
  }
  const inner = s.slice(1, s.indexOf(")")).trim();
  if (!inner) return "()V";
  // Check if already packed JVM descriptor args like "Landroid/content/Context;I"
  if (!inner.includes(",") && !inner.includes(" ") && (inner.includes(";") || /^[ZBCSIJFD\[L]/.test(inner))) {
    // Disambiguate single dotted Java class `(android.content.Context)` vs `(Landroid/content/Context;)`
    if (inner.includes(";") || /^[ZBCSIJFD]+$/.test(inner) || inner.startsWith("[")) {
      return `(${inner})V`;
    }
  }
  const descs = splitTopCommas(inner).map((part) => {
    const tokens = part.replace(/@\S+\s+/g, "").trim().split(/\s+/);
    return javaTypeToDesc(tokens[0]);
  });
  return `(${descs.join("")})V`;
}

function parseMethodSpec(raw) {
  let rest = raw.trim();
  const annotations = [];
  let callSuper = null;
  let nullableRet = false;
  const nullableParams = [];

  while (rest) {
    if (rest.startsWith("@")) {
      const m = rest.match(/^(@\S+)\s*(.*)$/);
      const ann = m[1];
      if (ann === "@Nullable" || ann === "@androidx.annotation.Nullable") {
        nullableRet = true;
      } else if (ann !== "@NonNull" && ann !== "@androidx.annotation.NonNull") {
        annotations.push(normAnnotationDesc(ann));
      }
      rest = m[2].trim();
      continue;
    }
    const m = rest.match(/^(public|protected|abstract|final|super|own)\b\s*(.*)$/);
    if (m) {
      if (m[1] === "super") callSuper = true;
      if (m[1] === "own") callSuper = false;
      rest = m[2].trim();
      continue;
    }
    break;
  }

  // Form 1: JVM descriptor form: `name (Args)Ret [key] [super|own]`
  const descForm = rest.match(
    /^([A-Za-z_$][A-Za-z0-9_$]*)\s+(\([^)]*\)(?:[ZBCSIJFDV]|\[+[^\s]+|L[^;\s]+;))(?:\s+([A-Za-z_][A-Za-z0-9_]*))?(?:\s+(super|own))?$/,
  );
  if (descForm) {
    const name = descForm[1];
    const descriptor = descForm[2];
    const key = descForm[3] || toSnakeCase(name);
    if (descForm[4] === "super") callSuper = true;
    if (descForm[4] === "own") callSuper = false;
    const retDesc = descriptor.slice(descriptor.indexOf(")") + 1);
    const autoSuper = callSuper !== null ? callSuper : false;
    return {
      name,
      descriptor,
      key,
      callSuper: autoSuper,
      annotations,
      nullableRet,
      nullableParams,
      retDesc,
    };
  }

  // Form 2: Java signature form: `<retType> <name>(<params>)`
  const lp = rest.indexOf("(");
  const rp = rest.lastIndexOf(")");
  if (lp <= 0 || rp < lp) {
    throw new Error(`Invalid @jni_method spec: "${raw}"`);
  }
  const head = rest.slice(0, lp).trim();
  const tail = rest.slice(rp + 1).trim();
  const headParts = head.split(/\s+/);
  if (headParts.length < 2) {
    throw new Error(`Expected "<retType> <name>(...)" in @jni_method: "${raw}"`);
  }
  const name = headParts[headParts.length - 1];
  const retJava = headParts.slice(0, -1).join(" ");
  const retDesc = javaTypeToDesc(retJava);
  const paramsText = rest.slice(lp + 1, rp).trim();
  const argDescs = [];
  if (paramsText) {
    for (const rawP of splitTopCommas(paramsText)) {
      let p = rawP.trim();
      let isNullable = false;
      while (p.startsWith("@")) {
        const pm = p.match(/^(@\S+)\s*(.*)$/);
        if (pm[1] === "@Nullable" || pm[1] === "@androidx.annotation.Nullable") {
          isNullable = true;
        }
        p = pm[2].trim();
      }
      nullableParams.push(isNullable);
      const pWords = p.split(/\s+/);
      argDescs.push(javaTypeToDesc(pWords[0]));
    }
  }
  const descriptor = `(${argDescs.join("")})${retDesc}`;
  let key = toSnakeCase(name);
  if (tail) {
    for (const tok of tail.split(/\s+/)) {
      if (tok === "super") callSuper = true;
      else if (tok === "own") callSuper = false;
      else if (/^[A-Za-z_][A-Za-z0-9_]*$/.test(tok)) key = tok;
    }
  }
  return {
    name,
    descriptor,
    key,
    callSuper: callSuper === true,
    annotations,
    nullableRet,
    nullableParams,
    retDesc,
  };
}

function parseDescriptor(desc) {
  if (!desc.startsWith("(") || !desc.includes(")")) {
    throw new Error(`Invalid JVM method descriptor: ${desc}`);
  }
  const close = desc.indexOf(")");
  const argPart = desc.slice(1, close);
  const ret = desc.slice(close + 1);
  const args = [];
  let i = 0;
  while (i < argPart.length) {
    let arr = "";
    while (argPart[i] === "[") {
      arr += "[";
      i++;
    }
    if (argPart[i] === "L") {
      const semi = argPart.indexOf(";", i);
      if (semi < 0) throw new Error(`Unterminated class type in ${desc}`);
      args.push(arr + argPart.slice(i, semi + 1));
      i = semi + 1;
    } else {
      args.push(arr + argPart[i]);
      i++;
    }
  }
  return { args, ret };
}

function unquoteSpec(raw) {
  const t = raw.trim();
  if (t.startsWith('"') && t.endsWith('"') && t.length >= 2) {
    return t.slice(1, -1).replace(/\\"/g, '"');
  }
  return t;
}

function scanMbtAnnotations(filePath, src) {
  const lines = src.split(/\r?\n/);
  const structs = [];
  let docDirectives = [];

  for (let i = 0; i < lines.length; i++) {
    const trimmed = lines[i].trim();
    if (trimmed.startsWith("///")) {
      const body = trimmed.slice(3).trim();
      const dm = body.match(/^@(jni_subclass|jni_implements|jni_ctor|jni_method)\s+(.+)$/);
      if (dm) {
        docDirectives.push({ tag: dm[1], value: unquoteSpec(dm[2]), line: i + 1 });
      }
      continue;
    }
    if (trimmed.startsWith("#") || trimmed === "") {
      continue;
    }
    const sm = trimmed.match(/^(?:pub(?:\([^)]*\))?\s+|priv\s+)?struct\s+([A-Za-z_][A-Za-z0-9_]*)\b/);
    if (sm && docDirectives.length > 0) {
      const name = sm[1];
      let superName = null;
      const interfaces = [];
      const ctors = [];
      const methods = [];
      for (const d of docDirectives) {
        if (d.tag === "jni_subclass") {
          superName = toInternalClass(d.value);
        } else if (d.tag === "jni_implements") {
          for (const part of splitTopCommas(d.value)) {
            interfaces.push(toInternalClass(part));
          }
        } else if (d.tag === "jni_ctor") {
          ctors.push(parseCtorSpec(d.value));
        } else if (d.tag === "jni_method") {
          methods.push(parseMethodSpec(d.value));
        }
      }
      if (!superName && interfaces.length > 0) {
        superName = "java/lang/Object";
      }
      if (!superName) {
        throw new Error(`${filePath}:${i + 1}: struct ${name} requires @jni_subclass or @jni_implements`);
      }
      if (ctors.length === 0) {
        ctors.push("()V");
      }
      structs.push({ name, superName, interfaces, ctors, methods });
    }
    docDirectives = [];
  }
  return structs;
}

function jvmDescToMoonType(desc, isNullableObj = true) {
  switch (desc) {
    case "V":
      return "Unit";
    case "Z":
      return "Bool";
    case "B":
      return "Byte";
    case "C":
      return "UInt16";
    case "S":
      return "Int16";
    case "I":
      return "Int";
    case "J":
      return "Int64";
    case "F":
      return "Float";
    case "D":
      return "Double";
    case "Ljava/lang/String;":
      return isNullableObj ? "String?" : "String";
    default:
      return isNullableObj ? "@JniRuntime.JObject?" : "@JniRuntime.JObject";
  }
}

function primUnboxName(desc) {
  return {
    Z: "bool",
    B: "byte",
    C: "char",
    S: "short",
    I: "int",
    J: "long",
    F: "float",
    D: "double",
  }[desc];
}

function primArgSetter(desc) {
  return {
    Z: "set_bool",
    B: "set_byte",
    C: "set_u16",
    S: "set_i16",
    I: "set_i32",
    J: "set_i64",
    F: "set_f32",
    D: "set_f64",
  }[desc];
}

function ctorSuffix(desc, index) {
  if (index === 0) return "";
  const { args } = parseDescriptor(desc);
  if (args.length === 0) return "_empty";
  const toks = args.map((d) => {
    if (d === "Ljava/lang/String;") return "string";
    if (d.startsWith("L")) {
      const cls = d.slice(1, -1);
      const last = cls.split("/").pop().split("$").pop();
      return toSnakeCase(last);
    }
    if (d.startsWith("[")) return "array";
    return primUnboxName(d) || "arg";
  });
  return "_" + toks.join("_");
}

function formatStubText(stubClass, item) {
  const lines = [`class ${stubClass}`, `super ${item.superName}`];
  for (const iface of item.interfaces) {
    lines.push(`iface ${iface}`);
  }
  for (const ctor of item.ctors) {
    lines.push(`ctor ${ctor}`);
  }
  for (const m of item.methods) {
    const mode = m.callSuper ? "super" : "own";
    const anns = m.annotations.length > 0 ? " " + m.annotations.join(" ") : "";
    lines.push(`method ${m.name} ${m.descriptor} ${m.key} ${mode}${anns}`);
  }
  return lines.join("\n") + "\n";
}

function emitMoonBitForStructs(pkgPrefix, items) {
  const out = [];
  out.push("// Generated by scripts/gen-jni-subclass.mjs. Do not edit.");
  out.push("");

  for (const item of items) {
    const { name, methods, ctors } = item;
    const stubInternal = `${pkgPrefix}/${name}`;
    const javaDotted = stubInternal.replace(/\//g, ".");
    const hostType = `${name}Host`;
    const traitName = `${name}Impl`;
    const snake = toSnakeCase(name);
    const dispatchFn = `dispatch_${snake}_subclass`;

    out.push(`///|`);
    out.push(`/// Java host reference for annotated subclass \`${javaDotted}\`.`);
    out.push(`pub struct ${hostType} {`);
    out.push(`  priv obj : @JniRuntime.JObject`);
    out.push(`}`);
    out.push("");
    out.push(`///|`);
    out.push(`pub fn ${hostType}::as_jobject(self : ${hostType}) -> @JniRuntime.JObject {`);
    out.push(`  self.obj`);
    out.push(`}`);
    out.push("");
    out.push(`///|`);
    out.push(`pub fn ${hostType}::from_jobject(obj : @JniRuntime.JObject) -> ${hostType} {`);
    out.push(`  { obj, }`);
    out.push(`}`);
    out.push("");
    out.push(`///|`);
    out.push(`pub fn ${hostType}::static_class_name() -> Bytes? {`);
    out.push(`  Some(b"${stubInternal}")`);
    out.push(`}`);
    out.push("");
    out.push(`///|`);
    out.push(`pub impl @JniRuntime.JavaObject for ${hostType} with as_jobject(self) {`);
    out.push(`  self.obj`);
    out.push(`}`);
    out.push("");
    out.push(`///|`);
    out.push(`pub impl @JniRuntime.JavaObject for ${hostType} with from_jobject(obj) {`);
    out.push(`  { obj, }`);
    out.push(`}`);
    out.push("");
    out.push(`///|`);
    out.push(`pub impl @JniRuntime.JavaObject for ${hostType} with static_class_name() {`);
    out.push(`  Some(b"${stubInternal}")`);
    out.push(`}`);
    out.push("");
    out.push(`///|`);
    out.push(`pub fn ${hostType}::impl_class_name() -> String {`);
    out.push(`  "${javaDotted}"`);
    out.push(`}`);
    out.push("");

    // Impl trait matching JniTools/subclass.mbt conventions
    out.push(`///|`);
    out.push(`/// MoonBit implementation contract for \`${javaDotted}\`.`);
    out.push(`pub(open) trait ${traitName} {`);
    for (const m of methods) {
      const parsed = parseDescriptor(m.descriptor);
      const paramTys = [
        "Self",
        hostType,
        ...parsed.args.map((ad, i) =>
          jvmDescToMoonType(
            ad,
            ad === "Ljava/lang/String;" ? m.nullableParams[i] === true : true,
          ),
        ),
      ];
      const retTy = jvmDescToMoonType(
        parsed.ret,
        parsed.ret === "Ljava/lang/String;" ? m.nullableRet : true,
      );
      out.push(`  ${m.key}(${paramTys.join(", ")}) -> ${retTy} raise`);
    }
    out.push(`}`);
    out.push("");

    // Dispatcher
    const fastKind = (parsed) => {
      const a = parsed.args;
      if (parsed.ret === "V") {
        if (a.length === 0) return "V";
        if (a.length === 1 && a[0] === "I") return "IV";
        if (a.length === 2 && a[0] === "I" && a[1] === "I") return "IIV";
        if (a.length === 4 && a[0] === "I" && a[1] === "I" && a[2] === "I" && a[3] === "I") {
          return "IIIIV";
        }
        if (
          a.length === 5 &&
          a[0] === "Z" &&
          a[1] === "I" &&
          a[2] === "I" &&
          a[3] === "I" &&
          a[4] === "I"
        ) {
          return "ZIIIIV";
        }
        if (a.length === 1 && a[0].startsWith("L")) return "LV";
      } else if (parsed.ret === "Z") {
        if (a.length === 1 && a[0].startsWith("L")) return "LZ";
      }
      return null;
    };
    const fastMethods = methods
      .map((m) => ({ m, parsed: parseDescriptor(m.descriptor), fk: fastKind(parseDescriptor(m.descriptor)) }))
      .filter((x) => x.fk !== null);
    const hasFast = fastMethods.length > 0;
    const fastDispatchFn = `${dispatchFn}_fast`;

    out.push(`///|`);
    out.push(`fn ${dispatchFn}(`);
    out.push(`  target : &${traitName},`);
    out.push(`  obj : @JniRuntime.JObject,`);
    out.push(`  key : String,`);
    out.push(`  args : Array[@JniRuntime.JObject?],`);
    out.push(`) -> @JniRuntime.JObject? raise {`);
    out.push(`  ignore(args)`);
    out.push(`  let host : ${hostType} = ${hostType}::from_jobject(obj)`);
    out.push(`  match key {`);
    for (const m of methods) {
      const parsed = parseDescriptor(m.descriptor);
      out.push(`    "${m.key}" => {`);
      const callArgs = ["host"];
      for (let i = 0; i < parsed.args.length; i++) {
        const ad = parsed.args[i];
        const avar = `a${i}`;
        const slot = `args[${i + 1}]`;
        const nullableArg = m.nullableParams[i] === true;
        if (ad === "Ljava/lang/String;") {
          if (nullableArg) {
            out.push(`      let ${avar} : String? = match ${slot} {`);
            out.push(`        Some(v) => Some(v.as_string())`);
            out.push(`        None => None`);
            out.push(`      }`);
          } else {
            out.push(`      let ${avar} : String = match ${slot} {`);
            out.push(`        Some(v) => v.as_string()`);
            out.push(`        None => ""`);
            out.push(`      }`);
          }
        } else if (ad.startsWith("L") || ad.startsWith("[")) {
          out.push(`      let ${avar} : @JniRuntime.JObject? = ${slot}`);
        } else {
          out.push(`      let ${avar} = @JniRuntime.unbox_${primUnboxName(ad)}(${slot})`);
        }
        callArgs.push(avar);
      }
      const callExpr = `target.${m.key}(${callArgs.join(", ")})`;
      const rd = parsed.ret;
      if (rd === "V") {
        out.push(`      ${callExpr}`);
        out.push(`      None`);
      } else if (rd === "Ljava/lang/String;") {
        if (m.nullableRet) {
          out.push(`      match ${callExpr} {`);
          out.push(`        Some(text) => @JniRuntime.jstring(text)`);
          out.push(`        None => None`);
          out.push(`      }`);
        } else {
          out.push(`      @JniRuntime.jstring(${callExpr})`);
        }
      } else if (rd.startsWith("L") || rd.startsWith("[")) {
        out.push(`      ${callExpr}`);
      } else {
        out.push(`      Some(@JniRuntime.box_${primUnboxName(rd)}(${callExpr}))`);
      }
      out.push(`    }`);
    }
    out.push(`    _ => None`);
    out.push(`  }`);
    out.push(`}`);
    out.push("");

    if (hasFast) {
      out.push(`///|`);
      out.push(`fn ${fastDispatchFn}(`);
      out.push(`  target : &${traitName},`);
      out.push(`  obj : @JniRuntime.JObject,`);
      out.push(`  key : String,`);
      out.push(`  obj0 : @JniRuntime.JObject?,`);
      out.push(`  a0 : Int,`);
      out.push(`  a1 : Int,`);
      out.push(`  a2 : Int,`);
      out.push(`  a3 : Int,`);
      out.push(`  a4 : Int,`);
      out.push(`) -> Int raise {`);
      out.push(`  ignore(obj0)`);
      out.push(`  ignore(a0)`);
      out.push(`  ignore(a1)`);
      out.push(`  ignore(a2)`);
      out.push(`  ignore(a3)`);
      out.push(`  ignore(a4)`);
      out.push(`  let host : ${hostType} = ${hostType}::from_jobject(obj)`);
      out.push(`  match key {`);
      for (const { m, parsed, fk } of fastMethods) {
        out.push(`    "${m.key}" => {`);
        if (fk === "V") {
          out.push(`      target.${m.key}(host)`);
          out.push(`      0`);
        } else if (fk === "IV") {
          out.push(`      target.${m.key}(host, a0)`);
          out.push(`      0`);
        } else if (fk === "IIV") {
          out.push(`      target.${m.key}(host, a0, a1)`);
          out.push(`      0`);
        } else if (fk === "IIIIV") {
          out.push(`      target.${m.key}(host, a0, a1, a2, a3)`);
          out.push(`      0`);
        } else if (fk === "ZIIIIV") {
          out.push(`      target.${m.key}(host, a0 != 0, a1, a2, a3, a4)`);
          out.push(`      0`);
        } else if (fk === "LV" || fk === "LZ") {
          const ad = parsed.args[0];
          const nullableArg = m.nullableParams[0] === true;
          if (ad === "Ljava/lang/String;") {
            if (nullableArg) {
              out.push(`      let arg0 : String? = match obj0 {`);
              out.push(`        Some(v) => Some(v.as_string())`);
              out.push(`        None => None`);
              out.push(`      }`);
            } else {
              out.push(`      let arg0 : String = match obj0 {`);
              out.push(`        Some(v) => v.as_string()`);
              out.push(`        None => ""`);
              out.push(`      }`);
            }
          } else {
            out.push(`      let arg0 : @JniRuntime.JObject? = obj0`);
          }
          if (fk === "LZ") {
            out.push(`      if target.${m.key}(host, arg0) { 1 } else { 0 }`);
          } else {
            out.push(`      target.${m.key}(host, arg0)`);
            out.push(`      0`);
          }
        }
        out.push(`    }`);
      }
      out.push(`    _ => 0`);
      out.push(`  }`);
      out.push(`}`);
      out.push("");
    }

    // Constructor cells & spawn methods
    const usedSuffixes = new Set();
    for (let idx = 0; idx < ctors.length; idx++) {
      const cdesc = ctors[idx];
      let suf = ctorSuffix(cdesc, idx);
      if (suf) {
        let base = suf;
        let k = 2;
        while (usedSuffixes.has(suf)) {
          suf = `${base}_${k++}`;
        }
        usedSuffixes.add(suf);
      }
      const cellName = `m_${snake}_stub_new${suf}`;
      const ctorHandleDesc = `(J${cdesc.slice(1)}`;
      out.push(`///|`);
      out.push(
        `let ${cellName} : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(b"${stubInternal}", b"<init>", b"${ctorHandleDesc}", false)`,
      );
      out.push("");
      const parsedCtor = parseDescriptor(cdesc);
      const paramDecls = parsedCtor.args.map((ad, j) => `p${j} : ${jvmDescToMoonType(ad, ad === "Ljava/lang/String;" ? false : true)}`);
      out.push(`///|`);
      out.push(`/// Instantiate \`${javaDotted}\` bound to \`self\`.`);
      out.push(
        `pub fn ${name}::spawn${suf}(${["target : &" + traitName, ...paramDecls].join(", ")}) -> ${hostType} raise @JniRuntime.JniError {`,
      );
      if (hasFast) {
        out.push(
          `  let handle = @JniRuntime.pin_override_fast(`,
        );
        out.push(`    (obj, key, args) => ${dispatchFn}(target, obj, key, args),`);
        out.push(
          `    (obj, key, obj0, a0, a1, a2, a3, a4) => ${fastDispatchFn}(target, obj, key, obj0, a0, a1, a2, a3, a4),`,
        );
        out.push(`  )`);
      } else {
        out.push(
          `  let handle = @JniRuntime.pin_override((obj, key, args) => ${dispatchFn}(target, obj, key, args))`,
        );
      }
      out.push(`  let args = @JniRuntime.Args::make(${parsedCtor.args.length + 1})`);
      out.push(`  args.set_i64(0, handle)`);
      const heldVars = [];
      for (let j = 0; j < parsedCtor.args.length; j++) {
        const ad = parsedCtor.args[j];
        const pname = `p${j}`;
        const slot = j + 1;
        if (ad === "Ljava/lang/String;") {
          const hv = `held${j}`;
          out.push(`  let ${hv} = match @JniRuntime.jstring(${pname}) {`);
          out.push(`    Some(obj) => obj`);
          out.push(`    None => @JniRuntime.null_object()`);
          out.push(`  }`);
          out.push(`  args.set_obj(${slot}, ${hv})`);
          heldVars.push(hv);
        } else if (ad.startsWith("L") || ad.startsWith("[")) {
          const hv = `held${j}`;
          out.push(`  let ${hv} = match ${pname} {`);
          out.push(`    Some(v) => v`);
          out.push(`    None => @JniRuntime.null_object()`);
          out.push(`  }`);
          out.push(`  args.set_obj(${slot}, ${hv})`);
          heldVars.push(hv);
        } else {
          out.push(`  args.${primArgSetter(ad)}(${slot}, ${pname})`);
        }
      }
      out.push(`  let made = ${cellName}.invoke_new(args)`);
      for (const hv of heldVars) {
        out.push(`  @JniRuntime.keepalive(${hv})`);
      }
      out.push(`  match made {`);
      out.push(`    Some(obj) => ${hostType}::from_jobject(obj)`);
      out.push(`    None => {`);
      out.push(`      @JniRuntime.drop_override(handle)`);
      out.push(`      @JniRuntime.check_jni()`);
      out.push(`      raise @JniRuntime.JniError::Missing`);
      out.push(`    }`);
      out.push(`  }`);
      out.push(`}`);
      out.push("");
    }

    for (const verb of ["register", "replace"]) {
      out.push(`///|`);
      out.push(
        `pub fn ${name}::${verb}_impl_factory(make : (${hostType}) -> &${traitName} raise) -> Unit raise @JniRuntime.JniError {`,
      );
      out.push(`  @JniRuntime.${verb}_override_factory("${stubInternal}", obj => {`);
      out.push(`    let target = make(${hostType}::from_jobject(obj))`);
      if (hasFast) {
        out.push(`    @JniRuntime.pin_override_fast(`);
        out.push(`      (stub, key, args) => ${dispatchFn}(target, stub, key, args),`);
        out.push(
          `      (stub, key, obj0, a0, a1, a2, a3, a4) => ${fastDispatchFn}(target, stub, key, obj0, a0, a1, a2, a3, a4),`,
        );
        out.push(`    )`);
      } else {
        out.push(`    @JniRuntime.pin_override((stub, key, args) => ${dispatchFn}(target, stub, key, args))`);
      }
      out.push(`  })`);
      out.push(`}`);
      out.push("");
    }
  }
  return out.join("\n");
}

function collectMbtFiles(inputs) {
  const out = [];
  const skipDirs = new Set(["_build", "_release", "generated", ".git", "node_modules"]);
  function walk(p) {
    const st = fs.statSync(p);
    if (st.isFile()) {
      if (p.endsWith(".mbt") && !p.endsWith(".generated.mbt") && !p.endsWith(".jni_subclass.mbt")) {
        out.push(p);
      }
      return;
    }
    if (st.isDirectory()) {
      for (const name of fs.readdirSync(p).sort()) {
        if (skipDirs.has(name)) continue;
        walk(path.join(p, name));
      }
    }
  }
  for (const inp of inputs) walk(inp);
  return out;
}

let moonfmtBin;
function findMoonfmt() {
  if (moonfmtBin !== undefined) return moonfmtBin;
  moonfmtBin = null;
  const dirs = (process.env.PATH || "").split(path.delimiter).filter(Boolean);
  dirs.push(path.join(os.homedir(), ".moon", "bin"));
  for (const d of dirs) {
    const p = path.join(d, "moonfmt");
    if (fs.existsSync(p)) {
      moonfmtBin = p;
      break;
    }
  }
  if (!moonfmtBin) {
    console.warn("gen-jni-subclass: moonfmt not found; writing unformatted MoonBit");
  }
  return moonfmtBin;
}

// moon is layout-sensitive: the formatter's output is the canonical form, so
// emitted MoonBit is normalised with moonfmt (when available) before it is
// compared with or written to disk.
function formatMoonBit(content) {
  const bin = findMoonfmt();
  if (!bin) return content;
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "gen-jni-subclass-"));
  try {
    const src = path.join(dir, "in.mbt");
    const dst = path.join(dir, "out.mbt");
    fs.writeFileSync(src, content, "utf8");
    const r = spawnSync(bin, [src, "-o", dst], { encoding: "utf8" });
    if (r.status !== 0) {
      throw new Error(`moonfmt failed: ${r.stderr || r.error || r.status}`);
    }
    return fs.readFileSync(dst, "utf8");
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

function writeOrCheck(filePath, content, opts) {
  const existing = fs.existsSync(filePath) ? fs.readFileSync(filePath, "utf8") : null;
  if (existing === content) return false;
  if (opts.check) {
    throw new Error(`Out of date: ${filePath}`);
  }
  if (!opts.dryRun) {
    fs.mkdirSync(path.dirname(filePath), { recursive: true });
    fs.writeFileSync(filePath, content, "utf8");
  }
  return true;
}

function writeBinaryOrCheck(filePath, buf, opts) {
  if (fs.existsSync(filePath)) {
    const existing = fs.readFileSync(filePath);
    if (existing.equals(buf)) return false;
  }
  if (opts.check) {
    throw new Error(`Out of date: ${filePath}`);
  }
  if (!opts.dryRun) {
    fs.mkdirSync(path.dirname(filePath), { recursive: true });
    fs.writeFileSync(filePath, buf);
  }
  return true;
}

/**
 * Standalone JVM version-49 .class writer mirroring JniTools/subclass_stub.mbt.
 * Lets downstream opraying/jni consumers emit .class bytecode for d8 without JniTools.
 */
function emitStubClassBytes(stubInternal, item, libName) {
  const HANDLER = "mbt/runtime/MbtHandler";
  const cpEntries = [];
  const cpMap = new Map();
  const addCp = (key, bytes) => {
    const hit = cpMap.get(key);
    if (hit !== undefined) return hit;
    const idx = cpEntries.length + 1;
    cpEntries.push(bytes);
    cpMap.set(key, idx);
    return idx;
  };
  const u16Bytes = (v) => [(v >> 8) & 0xff, v & 0xff];
  const u32Bytes = (v) => [(v >>> 24) & 0xff, (v >>> 16) & 0xff, (v >>> 8) & 0xff, v & 0xff];
  const cpUtf8 = (s) => {
    const utf8 = Buffer.from(s, "utf8");
    return addCp(`U:${s}`, Buffer.concat([Buffer.from([1, ...u16Bytes(utf8.length)]), utf8]));
  };
  const cpClass = (name) => {
    const ni = cpUtf8(name);
    return addCp(`C:${name}`, Buffer.from([7, ...u16Bytes(ni)]));
  };
  const cpString = (s) => {
    const ui = cpUtf8(s);
    return addCp(`S:${s}`, Buffer.from([8, ...u16Bytes(ui)]));
  };
  const cpNat = (name, desc) => {
    const ni = cpUtf8(name);
    const di = cpUtf8(desc);
    return addCp(`N:${name}:${desc}`, Buffer.from([12, ...u16Bytes(ni), ...u16Bytes(di)]));
  };
  const cpFieldRef = (cls, name, desc) => {
    const ci = cpClass(cls);
    const nat = cpNat(name, desc);
    return addCp(`F:${cls}:${name}:${desc}`, Buffer.from([9, ...u16Bytes(ci), ...u16Bytes(nat)]));
  };
  const cpMethodRef = (cls, name, desc) => {
    const ci = cpClass(cls);
    const nat = cpNat(name, desc);
    return addCp(`M:${cls}:${name}:${desc}`, Buffer.from([10, ...u16Bytes(ci), ...u16Bytes(nat)]));
  };

  const thisCls = cpClass(stubInternal);
  const superCls = cpClass(item.superName);
  const ifaceIdxs = item.interfaces.map((i) => cpClass(i));
  const codeAttrName = cpUtf8("Code");
  const rvaAttrName = cpUtf8("RuntimeVisibleAnnotations");
  const handleField = cpFieldRef(stubInternal, "handle", "J");
  const fields = [{ flags: 0x0002, name: cpUtf8("handle"), desc: cpUtf8("J") }];
  const methods = [];

  const slotSize = (d) => (d === "J" || d === "D" ? 2 : 1);
  const pushOpLoad = (code, d, slot) => {
    if (d === "Z" || d === "B" || d === "C" || d === "S" || d === "I") code.push(0x15, slot);
    else if (d === "J") code.push(0x16, slot);
    else if (d === "F") code.push(0x17, slot);
    else if (d === "D") code.push(0x18, slot);
    else code.push(0x19, slot);
  };
  const pushInt = (code, v) => {
    if (v >= 0 && v <= 5) code.push(0x03 + v);
    else if (v < 128) code.push(0x10, v & 0xff);
    else code.push(0x11, ...u16Bytes(v));
  };
  const pushLdcW = (code, idx) => code.push(0x13, ...u16Bytes(idx));
  const addCodeMethod = (flags, name, desc, codeArr, maxStack, maxLocals, annotations = []) => {
    const attrs = [];
    const codeBody = Buffer.from([
      ...u16Bytes(maxStack),
      ...u16Bytes(maxLocals),
      ...u32Bytes(codeArr.length),
      ...codeArr,
      0, 0, // exception_table_length
      0, 0, // attributes_count
    ]);
    attrs.push(Buffer.concat([Buffer.from([...u16Bytes(codeAttrName), ...u32Bytes(codeBody.length)]), codeBody]));
    if (annotations.length > 0) {
      const annBytes = [...u16Bytes(annotations.length)];
      for (const a of annotations) {
        annBytes.push(...u16Bytes(cpUtf8(a)), 0, 0);
      }
      const rvaBody = Buffer.from(annBytes);
      attrs.push(Buffer.concat([Buffer.from([...u16Bytes(rvaAttrName), ...u32Bytes(rvaBody.length)]), rvaBody]));
    }
    methods.push({ flags, name: cpUtf8(name), desc: cpUtf8(desc), attrs });
  };

  if (libName) {
    const clinit = [];
    pushLdcW(clinit, cpString(libName));
    clinit.push(0xb8, ...u16Bytes(cpMethodRef(HANDLER, "ensureLoaded", "(Ljava/lang/String;)V")));
    clinit.push(0xb1);
    addCodeMethod(0x0008, "<clinit>", "()V", clinit, 2, 0);
  }

  const trackRef = cpMethodRef(HANDLER, "track", "(Ljava/lang/Object;J)V");
  const adoptRef = cpMethodRef(HANDLER, "adopt", "(Ljava/lang/String;Ljava/lang/Object;)J");

  for (const ctorDesc of item.ctors) {
    const parsed = parseDescriptor(ctorDesc);
    for (const withHandle of [true, false]) {
      const code = [0x2a]; // aload_0
      let slot = withHandle ? 3 : 1;
      for (const ad of parsed.args) {
        pushOpLoad(code, ad, slot);
        slot += slotSize(ad);
      }
      const used = slot - (withHandle ? 3 : 1);
      code.push(0xb7, ...u16Bytes(cpMethodRef(item.superName, "<init>", ctorDesc)));
      if (withHandle) {
        code.push(0x2a, 0x1f, 0xb5, ...u16Bytes(handleField)); // aload_0; lload_1; putfield
      } else {
        code.push(0x2a);
        pushLdcW(code, cpString(stubInternal));
        code.push(0x2a, 0xb8, ...u16Bytes(adoptRef), 0xb5, ...u16Bytes(handleField));
      }
      code.push(0x2a, 0x2a, 0xb4, ...u16Bytes(handleField), 0xb8, ...u16Bytes(trackRef), 0xb1);
      const desc = withHandle ? `(J${ctorDesc.slice(1)}` : ctorDesc;
      addCodeMethod(0x0001, "<init>", desc, code, Math.max(4, used + 1), (withHandle ? 3 : 1) + used);
    }
  }

  const fastHelperFor = (args, ret) => {
    if (ret === "V") {
      if (args.length === 0) return ["callV", "(JLjava/lang/String;Ljava/lang/Object;)V"];
      if (args.length === 1 && args[0] === "I") return ["callIV", "(JLjava/lang/String;Ljava/lang/Object;I)V"];
      if (args.length === 2 && args[0] === "I" && args[1] === "I") return ["callIIV", "(JLjava/lang/String;Ljava/lang/Object;II)V"];
      if (args.length === 4 && args.every((a) => a === "I")) return ["callIIIIV", "(JLjava/lang/String;Ljava/lang/Object;IIII)V"];
      if (args.length === 5 && args[0] === "Z" && args.slice(1).every((a) => a === "I")) {
        return ["callZIIIIV", "(JLjava/lang/String;Ljava/lang/Object;ZIIII)V"];
      }
      if (args.length === 1 && (args[0].startsWith("L") || args[0].startsWith("["))) {
        return ["callLV", "(JLjava/lang/String;Ljava/lang/Object;Ljava/lang/Object;)V"];
      }
    } else if (ret === "Z") {
      if (args.length === 1 && (args[0].startsWith("L") || args[0].startsWith("["))) {
        return ["callLZ", "(JLjava/lang/String;Ljava/lang/Object;Ljava/lang/Object;)Z"];
      }
    }
    return null;
  };
  const boxMap = {
    Z: ["java/lang/Boolean", "(Z)Ljava/lang/Boolean;"],
    B: ["java/lang/Byte", "(B)Ljava/lang/Byte;"],
    C: ["java/lang/Character", "(C)Ljava/lang/Character;"],
    S: ["java/lang/Short", "(S)Ljava/lang/Short;"],
    I: ["java/lang/Integer", "(I)Ljava/lang/Integer;"],
    J: ["java/lang/Long", "(J)Ljava/lang/Long;"],
    F: ["java/lang/Float", "(F)Ljava/lang/Float;"],
    D: ["java/lang/Double", "(D)Ljava/lang/Double;"],
  };
  const unboxMap = {
    Z: ["toBool", "(Ljava/lang/Object;)Z", 0xac],
    B: ["toByte", "(Ljava/lang/Object;)B", 0xac],
    C: ["toChar", "(Ljava/lang/Object;)C", 0xac],
    S: ["toShort", "(Ljava/lang/Object;)S", 0xac],
    I: ["toInt", "(Ljava/lang/Object;)I", 0xac],
    J: ["toLong", "(Ljava/lang/Object;)J", 0xad],
    F: ["toFloat", "(Ljava/lang/Object;)F", 0xae],
    D: ["toDouble", "(Ljava/lang/Object;)D", 0xaf],
  };

  for (const m of item.methods) {
    const parsed = parseDescriptor(m.descriptor);
    const code = [];
    let used = 0;
    for (const ad of parsed.args) used += slotSize(ad);
    if (m.callSuper) {
      code.push(0x2a);
      let s = 1;
      for (const ad of parsed.args) {
        pushOpLoad(code, ad, s);
        s += slotSize(ad);
      }
      code.push(0xb7, ...u16Bytes(cpMethodRef(item.superName, m.name, m.descriptor)));
    }
    const fast = fastHelperFor(parsed.args, parsed.ret);
    if (fast) {
      code.push(0x2a, 0xb4, ...u16Bytes(handleField));
      pushLdcW(code, cpString(m.key));
      code.push(0x2a);
      let s = 1;
      for (const ad of parsed.args) {
        pushOpLoad(code, ad, s);
        s += slotSize(ad);
      }
      code.push(0xb8, ...u16Bytes(cpMethodRef(HANDLER, fast[0], fast[1])));
      code.push(parsed.ret === "Z" ? 0xac : 0xb1);
      addCodeMethod(0x0001, m.name, m.descriptor, code, Math.max(8, used + 4), used + 1, m.annotations);
      continue;
    }
    const callRef = cpMethodRef(HANDLER, "call", "(JLjava/lang/String;[Ljava/lang/Object;)Ljava/lang/Object;");
    const objCls = cpClass("java/lang/Object");
    code.push(0x2a, 0xb4, ...u16Bytes(handleField));
    pushLdcW(code, cpString(m.key));
    pushInt(code, parsed.args.length + 1);
    code.push(0xbd, ...u16Bytes(objCls), 0x59, 0x03, 0x2a, 0x53); // anewarray; dup; iconst_0; aload_0; aastore
    let s = 1;
    for (let idx = 0; idx < parsed.args.length; idx++) {
      const ad = parsed.args[idx];
      code.push(0x59);
      pushInt(code, idx + 1);
      pushOpLoad(code, ad, s);
      if (boxMap[ad]) {
        code.push(0xb8, ...u16Bytes(cpMethodRef(boxMap[ad][0], "valueOf", boxMap[ad][1])));
      }
      code.push(0x53);
      s += slotSize(ad);
    }
    code.push(0xb8, ...u16Bytes(callRef));
    if (parsed.ret === "V") {
      code.push(0x57, 0xb1);
    } else if (unboxMap[parsed.ret]) {
      const [uname, udesc, retOp] = unboxMap[parsed.ret];
      code.push(0xb8, ...u16Bytes(cpMethodRef(HANDLER, uname, udesc)), retOp);
    } else {
      const internal = parsed.ret.startsWith("L") && parsed.ret.endsWith(";")
        ? parsed.ret.slice(1, -1)
        : parsed.ret;
      code.push(0xc0, ...u16Bytes(cpClass(internal)), 0xb0);
    }
    addCodeMethod(0x0001, m.name, m.descriptor, code, Math.max(8, used + 1), used + 1, m.annotations);
  }

  const chunks = [
    Buffer.from([0xca, 0xfe, 0xba, 0xbe, 0x00, 0x00, 0x00, 0x31]), // magic + version 49
    Buffer.from(u16Bytes(cpEntries.length + 1)),
    ...cpEntries,
    Buffer.from([
      ...u16Bytes(0x0021), // ACC_PUBLIC | ACC_SUPER
      ...u16Bytes(thisCls),
      ...u16Bytes(superCls),
      ...u16Bytes(ifaceIdxs.length),
      ...ifaceIdxs.flatMap((i) => u16Bytes(i)),
      ...u16Bytes(fields.length),
      ...fields.flatMap((f) => [...u16Bytes(f.flags), ...u16Bytes(f.name), ...u16Bytes(f.desc), 0, 0]),
      ...u16Bytes(methods.length),
    ]),
  ];
  for (const m of methods) {
    chunks.push(Buffer.from([...u16Bytes(m.flags), ...u16Bytes(m.name), ...u16Bytes(m.desc), ...u16Bytes(m.attrs.length)]));
    chunks.push(...m.attrs);
  }
  chunks.push(Buffer.from([0, 0])); // class attributes_count
  return Buffer.concat(chunks);
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  const files = collectMbtFiles(opts.inputs);
  let generatedCount = 0;

  for (const file of files) {
    const src = fs.readFileSync(file, "utf8");
    const structs = scanMbtAnnotations(file, src);
    if (structs.length === 0) continue;

    const dir = path.dirname(file);
    const pkgBase = opts.pkg || path.basename(path.resolve(dir)).replace(/[^A-Za-z0-9_]/g, "_") || "App";
    const classPrefix = (opts.classPrefix || `mbt/sub/${pkgBase}`).replace(/\/+$/, "");

    for (const item of structs) {
      const stubInternal = `${classPrefix}/${item.name}`;
      const stubText = formatStubText(stubInternal, item);
      const stubPath = path.join(opts.stubDir, `${pkgBase}__${item.name}.stub`);
      writeOrCheck(stubPath, stubText, opts);
      if (opts.emitClasses) {
        const classPath = path.join(opts.emitClasses, `${stubInternal}.class`);
        const classBuf = emitStubClassBytes(stubInternal, item, opts.libName);
        writeBinaryOrCheck(classPath, classBuf, opts);
      }
    }

    const stem = path.basename(file, ".mbt");
    const mbtOutDir = opts.outDir || dir;
    const mbtOutPath = path.join(mbtOutDir, `${stem}.jni_subclass.mbt`);
    const mbtText = formatMoonBit(emitMoonBitForStructs(classPrefix, structs));
    writeOrCheck(mbtOutPath, mbtText, opts);
    generatedCount += structs.length;
  }

  console.log(`gen-jni-subclass: processed ${files.length} file(s), ${generatedCount} annotated struct(s)`);
}

main();
