// UCU Map Kit: the AI assistant bridge (Documentation~/mcp.md). Lets the kit's MCP server (Mcp~/MapKitMcp) run the kit's own
// functions in this Editor, typed commands only (McpBridgeCommands.cs), never code.
// - Off until the user chooses UCU Map Kit > AI Assistant Bridge > Turn On, and off again when Unity closes: the switch lives in
//   SessionState, which survives a script reload and nothing else.
// - Listens on 127.0.0.1 only, on a port the system picks. Each Unity session makes a random token; the port, the token and
//   this Editor's process id go to <project>/Library/MapKitBridge/bridge.json, which Turn Off and quitting delete. A request
//   without that token is refused.
// - Wire format: one UTF-8 JSON line in, {"protocol":1,"token","command","args"}, one line out, {"ok":true,"result"} or
//   {"ok":false,"error"}. The listener thread only reads and writes; each command runs on the main thread from
//   EditorApplication.update (a backgrounded Editor still pumps it; delayCall it does not, DEVELOPING.md), one at a time.
// The kit makes no other network connection, and this one carries nothing off the machine.
using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using UnityEditor;
using UnityEngine;
using Debug = UnityEngine.Debug;

namespace UCU.MapKit
{
    [InitializeOnLoad]
    public static class McpBridge
    {
        public const int Protocol = 1;
        const string MenuRoot = "UCU Map Kit/AI Assistant Bridge/";
        const string OnKey = "UCU.MapKit.McpBridge.On", TokenKey = "UCU.MapKit.McpBridge.Token";
        const int MaxRequest = 1024 * 1024;

        sealed class Work
        {
            public string command;
            public JObject args;
            public string reply;
            public readonly ManualResetEventSlim done = new ManualResetEventSlim(false);
        }

        static TcpListener listener;
        static Thread acceptThread;
        static volatile bool running;
        static readonly ConcurrentQueue<Work> queue = new ConcurrentQueue<Work>();
        static string token;

        public static bool IsOn => running;
        public static int Port { get; private set; }
        public static string DiscoveryFile => Path.Combine(Path.GetDirectoryName(Application.dataPath), "Library", "MapKitBridge", "bridge.json");

        static McpBridge()
        {
            AssemblyReloadEvents.beforeAssemblyReload += () => Stop(deleteFile: false, why: "Unity is reloading scripts; ask again in a moment.");
            EditorApplication.quitting += () => Stop(deleteFile: true, why: "Unity is closing.");
            EditorApplication.update += Pump;
            if (SessionState.GetBool(OnKey, false)) Start();
        }

        [MenuItem(MenuRoot + "Turn On")]
        static void TurnOn()
        {
            SessionState.SetBool(OnKey, true);
            Start();
        }

        [MenuItem(MenuRoot + "Turn On", true)]
        static bool CanTurnOn() => !running;

        [MenuItem(MenuRoot + "Turn Off")]
        static void TurnOff()
        {
            SessionState.SetBool(OnKey, false);
            Stop(deleteFile: true, why: "The bridge was turned off.");
            Debug.Log("UCU Map Kit: AI assistant bridge is off.");
        }

        [MenuItem(MenuRoot + "Turn Off", true)]
        static bool CanTurnOff() => running;

        static void Start()
        {
            if (running) return;
            token = SessionState.GetString(TokenKey, "");
            if (token.Length != 64)
            {
                var bytes = new byte[32];
                using (var rng = RandomNumberGenerator.Create()) rng.GetBytes(bytes);
                token = BitConverter.ToString(bytes).Replace("-", "").ToLowerInvariant();
                SessionState.SetString(TokenKey, token);
            }
            try
            {
                listener = new TcpListener(IPAddress.Loopback, 0);
                listener.Start();
                Port = ((IPEndPoint)listener.LocalEndpoint).Port;
                running = true;
                WriteDiscovery();
                acceptThread = new Thread(Accept) { IsBackground = true, Name = "UCU Map Kit bridge" };
                acceptThread.Start();
                Debug.Log($"UCU Map Kit: AI assistant bridge is on, listening on 127.0.0.1:{Port} for this Unity session only. UCU Map Kit > AI Assistant Bridge > Turn Off stops it.");
            }
            catch (Exception e)
            {
                running = false;
                Debug.LogError("UCU Map Kit: the AI assistant bridge could not start: " + e.Message);
            }
        }

        static void WriteDiscovery()
        {
            var j = new JObject
            {
                ["protocol"] = Protocol, ["port"] = Port, ["token"] = token, ["pid"] = Process.GetCurrentProcess().Id,
                ["project"] = Path.GetDirectoryName(Application.dataPath), ["unity"] = Application.unityVersion, ["started"] = DateTime.UtcNow.ToString("o"),
            };
            Directory.CreateDirectory(Path.GetDirectoryName(DiscoveryFile));
            var tmp = DiscoveryFile + ".tmp";
            File.WriteAllText(tmp, j.ToString(Formatting.Indented));
            if (File.Exists(DiscoveryFile)) File.Delete(DiscoveryFile);
            File.Move(tmp, DiscoveryFile);
        }

        static void Stop(bool deleteFile, string why)
        {
            if (running)
            {
                running = false;
                try { listener.Stop(); } catch (Exception) { }
            }
            // Whatever is still queued is answered, so no caller waits for a reply that will not come.
            while (queue.TryDequeue(out var w)) { w.reply = Error(why); w.done.Set(); }
            if (deleteFile) try { File.Delete(DiscoveryFile); } catch (Exception) { }
        }

        static void Accept()
        {
            while (running)
            {
                TcpClient client;
                try { client = listener.AcceptTcpClient(); }
                catch (Exception) { return; } // Stop() closed the listener
                ThreadPool.QueueUserWorkItem(_ => Serve(client));
            }
        }

        static void Serve(TcpClient client)
        {
            using (client)
            {
                try
                {
                    client.ReceiveTimeout = 10000;
                    var stream = client.GetStream();
                    var line = ReadLine(stream);
                    string reply;
                    JObject req = null;
                    try { req = line == null ? null : JObject.Parse(line); } catch (JsonException) { }
                    if (req == null) reply = Error("The request is not one JSON line.");
                    else if (!TokenMatches((string)req["token"])) reply = Error("The bridge token does not match. Turn the bridge off and on again, then ask the assistant to retry.");
                    else if ((int?)req["protocol"] != Protocol) reply = Error($"This Editor speaks bridge protocol {Protocol}. Build the MCP server from the same kit (Mcp~/install.ps1).");
                    else
                    {
                        var work = new Work { command = (string)req["command"] ?? "", args = req["args"] as JObject ?? new JObject() };
                        queue.Enqueue(work);
                        work.done.Wait();
                        reply = work.reply;
                    }
                    var bytes = Encoding.UTF8.GetBytes(reply + "\n");
                    stream.Write(bytes, 0, bytes.Length);
                }
                catch (Exception e) when (e is IOException || e is SocketException || e is ObjectDisposedException) { }
            }
        }

        static string ReadLine(NetworkStream stream)
        {
            var buffer = new MemoryStream();
            var one = new byte[4096];
            while (buffer.Length <= MaxRequest)
            {
                int n = stream.Read(one, 0, one.Length);
                if (n == 0) return buffer.Length == 0 ? null : Encoding.UTF8.GetString(buffer.ToArray());
                int nl = Array.IndexOf(one, (byte)'\n', 0, n);
                buffer.Write(one, 0, nl >= 0 ? nl : n);
                if (nl >= 0) return Encoding.UTF8.GetString(buffer.ToArray());
            }
            return null;
        }

        static bool TokenMatches(string given)
        {
            if (string.IsNullOrEmpty(given) || string.IsNullOrEmpty(token)) return false;
            var a = Encoding.UTF8.GetBytes(given);
            var b = Encoding.UTF8.GetBytes(token);
            return a.Length == b.Length && CryptographicOperations.FixedTimeEquals(a, b);
        }

        static string Error(string message) => new JObject { ["ok"] = false, ["error"] = message }.ToString(Formatting.None);

        // Main thread: one command after another, each answered whatever happens.
        static void Pump()
        {
            while (queue.TryDequeue(out var w))
            {
                try
                {
                    var result = McpBridgeCommands.Run(w.command, w.args);
                    w.reply = new JObject { ["ok"] = true, ["result"] = result ?? new JObject() }.ToString(Formatting.None);
                }
                catch (McpBridgeCommands.Refused e) { w.reply = Error(e.Message); }
                catch (Exception e)
                {
                    Debug.LogException(e);
                    w.reply = Error($"{w.command} failed in the Editor: {e.GetType().Name}: {e.Message} (the Console has the stack trace).");
                }
                finally { w.done.Set(); }
            }
        }
    }
}
