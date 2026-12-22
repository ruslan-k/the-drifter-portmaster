using System;
using System.IO;
using System.Linq;
using Mono.Cecil;
using Mono.Cecil.Cil;

class Program
{
    static int Main(string[] args)
    {
        if (args.Length >= 3 && args[0] == "--incontrol")
            return PatchInControl(args[1], args[2]);
        if (args.Length >= 3 && args[0] == "--postprocess")
            return PatchPostProcessing(args[1], args[2]);

        if (args.Length < 2)
        {
            Console.Error.WriteLine("Usage: DrifterPatcher <in Assembly-CSharp.dll> <out Assembly-CSharp.dll>");
            Console.Error.WriteLine("       DrifterPatcher --incontrol <in InControl.dll> <out InControl.dll>");
            Console.Error.WriteLine("       DrifterPatcher --postprocess <in Unity.Postprocessing.Runtime.dll> <out Unity.Postprocessing.Runtime.dll>");
            return 1;
        }

        string inPath = args[0];
        string outPath = args[1];
        string managedDir = Path.GetDirectoryName(Path.GetFullPath(inPath))!;

        var resolver = new DefaultAssemblyResolver();
        resolver.AddSearchDirectory(managedDir);
        var readerParams = new ReaderParameters { AssemblyResolver = resolver, ReadWrite = false };

        using var asm = AssemblyDefinition.ReadAssembly(inPath, readerParams);
        var mod = asm.MainModule;

        var st = mod.Types.FirstOrDefault(t => t.Name == "SystemSteam");
        if (st == null)
        {
            Console.Error.WriteLine("ERROR: SystemSteam type not found");
            return 1;
        }

        // 1. SystemSteam.Enabled() -> false
        PatchReturnBool(st, "Enabled", false);
        // 2. SystemSteam.get_Initialized() -> false
        PatchReturnBool(st, "get_Initialized", false);
        // 3. SystemSteam.IsSteamDeck() -> false (prevents SteamUtils.IsSteamRunningOnSteamDeck InvalidOperationException)
        PatchReturnBool(st, "IsSteamDeck", false);
        // 4. SystemSteam.GetStartupLanguage() -> "english" (prevents SteamApps.GetCurrentGameLanguage aborting PowerQuest.Start)
        PatchReturnString(st, "GetStartupLanguage", "english");
        // 5. SystemSteam.OnEnable() / Update() -> no-op
        PatchNoOp(st, "OnEnable");
        PatchNoOp(st, "Update");

        // 6. SystemSteam.Awake() -> keep Singleton registration & DontDestroyOnLoad, skip SteamAPI.Init()
        var awake = st.Methods.First(m => m.Name == "Awake");
        var il = awake.Body.GetILProcessor();
        // Find the call to Object::DontDestroyOnLoad and insert a Ret immediately after it
        var ddol = awake.Body.Instructions.FirstOrDefault(i =>
            i.OpCode == OpCodes.Call && i.Operand is MethodReference mr && mr.Name == "DontDestroyOnLoad");
        if (ddol == null)
        {
            Console.Error.WriteLine("ERROR: DontDestroyOnLoad not found in SystemSteam.Awake");
            return 1;
        }
        // Truncate everything after DontDestroyOnLoad and append Ret
        int ddolIdx = awake.Body.Instructions.IndexOf(ddol);
        while (awake.Body.Instructions.Count > ddolIdx + 1)
            awake.Body.Instructions.RemoveAt(awake.Body.Instructions.Count - 1);
        il.Append(il.Create(OpCodes.Ret));
        awake.Body.ExceptionHandlers.Clear();
        Console.WriteLine("[DrifterPatcher] Patched SystemSteam.Awake() (singleton kept, SteamAPI.Init skipped)");

        // 7. Lock handheld controller mode in SystemInput.Start() (m_forceController = true)
        //    Prevents stray touch/pointer coordinates from kicking the game into mouse mode
        //    (which shows a stuck crosshair cursor and disables Left Stick walk & RT interact).
        var si = mod.Types.FirstOrDefault(t => t.Name == "SystemInput");
        if (si != null)
        {
            var fcField = si.Fields.FirstOrDefault(f => f.Name == "m_forceController");
            var siStart = si.Methods.FirstOrDefault(m => m.Name == "Start" && m.HasBody);
            if (fcField != null && siStart != null)
            {
                var siIl = siStart.Body.GetILProcessor();
                var first = siStart.Body.Instructions[0];
                siIl.InsertBefore(first, siIl.Create(OpCodes.Ldarg_0));
                siIl.InsertBefore(first, siIl.Create(OpCodes.Ldc_I4_1));
                siIl.InsertBefore(first, siIl.Create(OpCodes.Stfld, fcField));
                Console.WriteLine("[DrifterPatcher] Patched SystemInput.Start() -> m_forceController = true");
            }
        }

        // 8. Keep GUI gamepad/keyboard navigation active in QuestMenuManager
        //    - Set m_kbActive = true in QuestMenuManager.Awake() so menus (Title, Pause, Options,
        //      Save/Load) auto-focus their first clickable button immediately on open.
        //    - Prevent mouse-position delta in QuestMenuManager.UpdateKb() from clearing m_kbActive
        //      and relinquishing menu focus.
        var qmm = mod.Types.FirstOrDefault(t => t.Name == "QuestMenuManager");
        if (qmm != null)
        {
            var kbActiveField = qmm.Fields.FirstOrDefault(f => f.Name == "m_kbActive");
            var qmmAwake = qmm.Methods.FirstOrDefault(m => m.Name == "Awake" && m.HasBody);
            if (kbActiveField != null && qmmAwake != null)
            {
                var qIl = qmmAwake.Body.GetILProcessor();
                var first = qmmAwake.Body.Instructions[0];
                qIl.InsertBefore(first, qIl.Create(OpCodes.Ldarg_0));
                qIl.InsertBefore(first, qIl.Create(OpCodes.Ldc_I4_1));
                qIl.InsertBefore(first, qIl.Create(OpCodes.Stfld, kbActiveField));
                Console.WriteLine("[DrifterPatcher] Patched QuestMenuManager.Awake() -> m_kbActive = true");
            }

            var updateKb = qmm.Methods.FirstOrDefault(m => m.Name == "UpdateKb" && m.HasBody);
            if (kbActiveField != null && updateKb != null)
            {
                int patchedStores = 0;
                for (int i = 1; i < updateKb.Body.Instructions.Count; i++)
                {
                    var ins = updateKb.Body.Instructions[i];
                    var prev = updateKb.Body.Instructions[i - 1];
                    if (ins.OpCode == OpCodes.Stfld && ins.Operand is FieldReference fr && fr.Name == "m_kbActive" &&
                        prev.OpCode == OpCodes.Ldc_I4_0)
                    {
                        prev.OpCode = OpCodes.Ldc_I4_1;
                        patchedStores++;
                    }
                }
                Console.WriteLine($"[DrifterPatcher] Patched QuestMenuManager.UpdateKb() ({patchedStores} mouse-relinquish store(s) neutralized)");
            }
        }

        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(outPath))!);
        asm.Write(outPath);
        Console.WriteLine($"[DrifterPatcher] Wrote {outPath}");
        return 0;
    }

    static void PatchReturnBool(TypeDefinition t, string name, bool val)
    {
        var m = t.Methods.First(x => x.Name == name);
        m.Body.Instructions.Clear();
        m.Body.ExceptionHandlers.Clear();
        m.Body.Variables.Clear();
        var il = m.Body.GetILProcessor();
        il.Append(il.Create(val ? OpCodes.Ldc_I4_1 : OpCodes.Ldc_I4_0));
        il.Append(il.Create(OpCodes.Ret));
        Console.WriteLine($"[DrifterPatcher] Patched {t.Name}.{name}() -> {val}");
    }

    static void PatchReturnString(TypeDefinition t, string name, string val)
    {
        var m = t.Methods.First(x => x.Name == name);
        m.Body.Instructions.Clear();
        m.Body.ExceptionHandlers.Clear();
        m.Body.Variables.Clear();
        var il = m.Body.GetILProcessor();
        il.Append(il.Create(OpCodes.Ldstr, val));
        il.Append(il.Create(OpCodes.Ret));
        Console.WriteLine($"[DrifterPatcher] Patched {t.Name}.{name}() -> \"{val}\"");
    }

    static void PatchNoOp(TypeDefinition t, string name)
    {
        var m = t.Methods.First(x => x.Name == name);
        m.Body.Instructions.Clear();
        m.Body.ExceptionHandlers.Clear();
        m.Body.Variables.Clear();
        var il = m.Body.GetILProcessor();
        il.Append(il.Create(OpCodes.Ret));
        Console.WriteLine($"[DrifterPatcher] Patched {t.Name}.{name}() -> no-op");
    }

    // Windows builds of InControl compile Utility.GetPlatformName() with #if UNITY_STANDALONE_WIN,
    // hardcoding GetWindowsVersion() instead of SystemInfo.operatingSystem + " " + SystemInfo.deviceModel.
    // On the Android player (PortMaster ua_host), that causes InControl to load only Windows device
    // profiles (e.g. Xbox360WindowsUnityProfile, where Button 7 = Start -> R2 opens Pause menu!).
    // Patch GetPlatformName(bool uppercase) to the non-Windows InControl implementation so Android
    // profiles (Xbox360AndroidUnityProfile / XboxOneBluetoothAndroidUnityProfile) are matched properly.
    static int PatchInControl(string inPath, string outPath)
    {
        string managedDir = Path.GetDirectoryName(Path.GetFullPath(inPath))!;
        var resolver = new DefaultAssemblyResolver();
        resolver.AddSearchDirectory(managedDir);
        var readerParams = new ReaderParameters { AssemblyResolver = resolver, ReadWrite = false };

        using var asm = AssemblyDefinition.ReadAssembly(inPath, readerParams);
        var mod = asm.MainModule;

        var util = mod.Types.FirstOrDefault(t => t.FullName == "InControl.Utility");
        var gpn = util?.Methods.FirstOrDefault(m => m.Name == "GetPlatformName");
        if (gpn == null)
        {
            Console.Error.WriteLine("ERROR: InControl.Utility.GetPlatformName not found");
            return 1;
        }

        // Reuse the exact ToUpper MethodReference and [netstandard]System.String TypeReference already in GetPlatformName
        var toUpperRef = gpn.Body.Instructions
            .Select(i => i.Operand as MethodReference)
            .FirstOrDefault(mr => mr != null && mr.Name == "ToUpper" && mr.Parameters.Count == 0);
        if (toUpperRef == null)
        {
            Console.Error.WriteLine("ERROR: String.ToUpper() reference not found in GetPlatformName");
            return 1;
        }
        var strTypeRef = toUpperRef.DeclaringType;
        var coreRef = mod.AssemblyReferences.First(r => r.Name == "UnityEngine.CoreModule");
        var sysInfoRef = new TypeReference("UnityEngine", "SystemInfo", mod, coreRef);

        var getOs = new MethodReference("get_operatingSystem", strTypeRef, sysInfoRef) { HasThis = false };
        var getModel = new MethodReference("get_deviceModel", strTypeRef, sysInfoRef) { HasThis = false };
        var concat3 = new MethodReference("Concat", strTypeRef, strTypeRef) { HasThis = false };
        concat3.Parameters.Add(new ParameterDefinition(strTypeRef));
        concat3.Parameters.Add(new ParameterDefinition(strTypeRef));
        concat3.Parameters.Add(new ParameterDefinition(strTypeRef));

        gpn.Body.Instructions.Clear();
        gpn.Body.ExceptionHandlers.Clear();
        gpn.Body.Variables.Clear();
        var vText = new VariableDefinition(strTypeRef);
        gpn.Body.Variables.Add(vText);
        gpn.Body.InitLocals = true;

        var il = gpn.Body.GetILProcessor();
        var lblUpper = il.Create(OpCodes.Ldloc_0);

        il.Append(il.Create(OpCodes.Call, getOs));
        il.Append(il.Create(OpCodes.Ldstr, " "));
        il.Append(il.Create(OpCodes.Call, getModel));
        il.Append(il.Create(OpCodes.Call, concat3));
        il.Append(il.Create(OpCodes.Stloc_0));
        il.Append(il.Create(OpCodes.Ldarg_0));
        il.Append(il.Create(OpCodes.Brtrue_S, lblUpper));
        il.Append(il.Create(OpCodes.Ldloc_0));
        il.Append(il.Create(OpCodes.Ret));
        il.Append(lblUpper);
        il.Append(il.Create(OpCodes.Callvirt, toUpperRef));
        il.Append(il.Create(OpCodes.Ret));

        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(outPath))!);
        asm.Write(outPath);
        Console.WriteLine($"[DrifterPatcher] Patched InControl.Utility.GetPlatformName() -> SystemInfo.operatingSystem + deviceModel; wrote {outPath}");
        return 0;
    }

    // On mobile tile-based GPUs (Mali / Adreno, where SystemInfo.usesLoadStoreActions == true),
    // PostProcessLayer.OnPreCull() logs a full-stack-trace Debug.LogWarning on EVERY frame whenever
    // the camera uses a letterboxed viewport (Camera.rect != (0,0,1,1)) -- e.g. on 4:3 handhelds
    // (640x480) where PowerQuest letterboxes 16:10 content with 40px top/bottom bars.
    // That causes continuous Mono GC churn, CPU hitches, and megabytes of SD-card log spam.
    // Short-circuit the usesLoadStoreActions warning guard to match desktop behavior.
    static int PatchPostProcessing(string inPath, string outPath)
    {
        string managedDir = Path.GetDirectoryName(Path.GetFullPath(inPath))!;
        var resolver = new DefaultAssemblyResolver();
        resolver.AddSearchDirectory(managedDir);
        var readerParams = new ReaderParameters { AssemblyResolver = resolver, ReadWrite = false };

        using var asm = AssemblyDefinition.ReadAssembly(inPath, readerParams);
        var mod = asm.MainModule;

        var ppl = mod.Types.FirstOrDefault(t => t.FullName == "UnityEngine.Rendering.PostProcessing.PostProcessLayer");
        var onPreCull = ppl?.Methods.FirstOrDefault(m => m.Name == "OnPreCull" && m.HasBody);
        if (onPreCull == null)
        {
            Console.Error.WriteLine("ERROR: PostProcessLayer.OnPreCull not found");
            return 1;
        }

        var insns = onPreCull.Body.Instructions;
        bool patched = false;
        for (int i = 0; i < insns.Count - 1; i++)
        {
            if (insns[i].OpCode == OpCodes.Call &&
                insns[i].Operand is MethodReference mr &&
                mr.Name == "get_usesLoadStoreActions" &&
                (insns[i + 1].OpCode == OpCodes.Brfalse_S || insns[i + 1].OpCode == OpCodes.Brfalse))
            {
                insns[i].OpCode = OpCodes.Nop;
                insns[i].Operand = null;
                insns[i + 1].OpCode = insns[i + 1].OpCode == OpCodes.Brfalse_S ? OpCodes.Br_S : OpCodes.Br;
                patched = true;
                break;
            }
        }

        if (!patched)
        {
            Console.Error.WriteLine("ERROR: get_usesLoadStoreActions warning guard not found in PostProcessLayer.OnPreCull");
            return 1;
        }

        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(outPath))!);
        asm.Write(outPath);
        Console.WriteLine($"[DrifterPatcher] Silenced PostProcessLayer.OnPreCull() non-fullscreen viewport warning; wrote {outPath}");
        return 0;
    }
}
