// Black-box test. Read the screen and the generated PRG's destination in RAM.
// The emulator owns its stock ROMs. The test only opens IffyDOS artifacts.
import assert from "node:assert/strict";
import {readFile} from "node:fs/promises";
import {dirname, resolve, join} from "node:path";
import {pathToFileURL, fileURLToPath} from "node:url";
import {setTimeout as delay} from "node:timers/promises";

const args = process.argv.slice(2);
const modulePath = resolve(args[0]);
const host = args[1] ?? "iffy";
const drive = args[2] ?? "iffy";
const test = args[3] ?? "short";
const profile = args[4] ?? "standard";
const verbose = !!process.env.IFFY_TEST_VERBOSE;
const dist = resolve(dirname(fileURLToPath(import.meta.url)), "../dist");
const factory = (await import(pathToFileURL(modulePath))).default;
const log = (line) => { if (verbose && /error|attach|kernal|speed|dos1541/i.test(line)) console.error(line); };
const emu = await factory({noInitialRun:true, locateFile:n => join(dirname(modulePath),n), print:log, printErr:log});
const c = (name, ret, types, vals) => emu.ccall("vice_web_"+name,ret,types,vals);
async function mount(name) {
    const target = "/"+name;
    emu.FS.writeFile(target, new Uint8Array(await readFile(join(dist,name))));
    return target;
}
function setting(name, value) {
    const result = c("set_resource","number",["string","string"],[name,String(value)]);
    assert.equal(result,0,name);
}
function ram(address, length) {
    assert.ok(address >= 0 && address+length <= 0xd000 && !(address < 0xc000 && address+length > 0xa000));
    const data = [];
    while (length) {
        const chunk = Math.min(256,length);
        const p = emu._vice_web_monitor_memory_read(address,chunk);
        data.push(...emu.HEAPU8.subarray(p,p+chunk));
        address += chunk;
        length -= chunk;
    }
    return data;
}
function screen() {
    const data = ram(0x0400,1000);
    const rows = [];
    for (let i=0;i<1000;i+=40) rows.push(data.slice(i,i+40).map(b => {
        b &= 127;
        return String.fromCharCode(b < 32 ? b+64 : b);
    }).join("").trimEnd());
    return rows.join("\n").trim();
}
async function until(description, condition, limit=12000) {
    const start=Date.now();
    while(Date.now()-start < limit) {
        if(condition()) return;
        await delay(25);
    }
    throw new Error(description+" timed out. Screen:\n"+screen());
}
async function type(command) {
    const before=(screen().match(/READY\./g)||[]).length;
    // The guest keyboard FIFO is a documented KERNAL interface. Paste enters
    // normal direct-mode commands. It never writes a file or program into RAM.
    const bytes=Array.from(command+"\r",ch=>ch.charCodeAt(0));
    for(let i=0;i<bytes.length;i+=8) {
        await until("guest keyboard",()=>ram(0xc6,1)[0]===0);
        const batch=bytes.slice(i,i+8);
        c("monitor_memory_write","number",["number","array","number"],[0x277,batch,batch.length]);
        c("monitor_memory_write","number",["number","array","number"],[0xc6,[batch.length],1]);
    }
    return before;
}
async function complete(command, limit) {
    const before=await type(command);
    await until(command,() => (screen().match(/READY\./g)||[]).length>before,limit);
    const bottom=screen().split(command).at(-1);
    assert.ok(!bottom.includes("?"),screen());
}
try {
    // Populate this isolated emulator's transient ROM slots before power-on.
    // Early VICE memory maps can cache the default slot across a live change.
    if(host==="iffy") {
        emu.FS.writeFile("/vice/share/vice/C64/kernal-901227-03.bin",await readFile(join(dist,"iffydos-kernal-"+profile+".rom")));
        emu.FS.writeFile("/vice/share/vice/C64/chargen-901225-01.bin",await readFile(join(dist,"iffydos-chargen-"+profile+".rom")));
    }
    if(drive==="iffy") emu.FS.writeFile("/vice/share/vice/DRIVES/dos1541-325302-01+901229-05.bin",await readFile(join(dist,"iffydos-1541.rom")));
    emu._vice_web_boot();
    await until("VICE boot",()=>emu._vice_web_frame_number()>5);
    setting("Drive8TrueEmulation",1);
    setting("Drive8Type",1541);
    setting("TrapDevice8",0);
    if(host==="iffy") {
        setting("KernalName",await mount("iffydos-kernal-"+profile+".rom"));
        setting("ChargenName",await mount("iffydos-chargen-"+profile+".rom"));
    }
    if(drive==="iffy") setting("DosName1541",await mount("iffydos-1541.rom"));
    const disk=await mount("iffydos-test.d64");
    assert.equal(c("attach_disk","number",["number","string"],[8,disk]),0);
    const resetFrame=emu._vice_web_frame_number();
    emu._vice_web_reset(1);
    emu._vice_web_set_warp_enabled(1);
    await until("first frames after reset",()=>emu._vice_web_frame_number()>resetFrame+15);
    await until("guest boot",()=>screen().includes("READY."));
    if(host==="iffy") assert.match(screen(),/IFFYDOS/);
    if(test==="status") {
        await complete(host==="iffy"?"!STATUS 8":"OPEN15,8,15:INPUT#15,A,B$,C,D:PRINTB$:CLOSE15");
        assert.match(screen(),drive==="iffy"?/IFFYDOS 1541/:/1541|OK/);
    } else if(test==="dir") {
        await complete("!DIR 8",40000);
        assert.match(screen(),/"IFFYTEST"/);
        assert.match(screen(),/"SINGLE"/);
    } else {
        const benchmark=test.startsWith("bench");
        const longer=test==="long" || test==="fast" || benchmark;
        if(benchmark) await complete('LOAD"BENCH",8,1',35000);
        const paired=["fast","fastshort","benchfast"].includes(test);
        if(paired) {
            await complete("!PAIR 8");
            assert.match(screen(),/IFFYDOS PEER/);
        }
        const file=longer?"IFFYTEST":"SINGLE";
        await complete(benchmark?"SYS3072":'LOAD"'+file+'",8,1',longer?120000:35000);
        const bytes=ram(0x2000,longer?16384:1);
        for(let i=0;i<bytes.length;i++) assert.equal(bytes[i],longer?(i*73+(i>>7)+19)&255:0x5a,"payload offset "+i);
        if(paired && host==="iffy") assert.equal(ram(0xceaa,1)[0],longer?129:1,"committed private frames");
        if(benchmark) {
            const result=ram(0x0f00,8);
            assert.deepEqual(result.slice(4,7),[0,0x60,0]);
            console.log("C64 cycles",Buffer.from(result).readUInt32LE(0));
        }
    }
    console.log(JSON.stringify({host,drive,test,profile,result:"pass",screen:screen().split("\n").filter(Boolean).slice(-12)}));
    process.exit(0);
} catch(error) {
    if(host==="iffy" && verbose && test!=="status" && screen().includes("?DISK ERROR")) {
        await complete("!STATUS 8").catch(()=>{});
        console.error(screen().split("\n").slice(-7).join(" "));
    }

    console.error(String(error));
    process.exit(1);
}
