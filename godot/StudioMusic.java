package studio;

import android.app.Activity;
import android.content.ClipData;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.media.MediaMetadataRetriever;
import android.net.Uri;
import android.os.Build;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.util.Base64;
import android.view.Display;
import android.view.WindowManager;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collection;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Queue;
import java.util.Set;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.Semaphore;
import java.util.concurrent.ThreadFactory;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Android SAF music library plugin for Studio.
 *
 * <h2>Godot methods</h2>
 * <ul>
 *   <li>{@code density() -> float}, {@code refresh() -> void}: unchanged display helpers.</li>
 *   <li>{@code choose() -> void}: adds a folder tree root (ACTION_OPEN_DOCUMENT_TREE). Existing
 *       roots and their persisted read grants are kept. Result is an asynchronous scan signal
 *       plus pages. Cancel produces {@code {"cancelled":true}}.</li>
 *   <li>{@code pickSongs() -> void}: opens ACTION_OPEN_DOCUMENT with EXTRA_ALLOW_MULTIPLE and
 *       MIME type audio/mpeg. Every selected document gets a persisted read grant. Picking a
 *       song explicitly clears its prior removeSong exclusion. Cancel produces
 *       {@code {"cancelled":true}}. If no selection could be persisted, {@code {"denied":true}}
 *       is emitted; individual documents that cannot be persisted are skipped.</li>
 *   <li>{@code restore() -> void}: cancels any scan in flight and rescans every stored folder
 *       root recursively plus every picked document. The legacy {@code folder} preference is
 *       migrated into the roots list instead of being dropped.</li>
 *   <li>{@code cancelScan() -> void}: invalidates the current scan, clears queued pages and
 *       interrupts the scanner. If a scan was active, emits
 *       {@code {"scan":true,"done":true,"cancelled":true,"progress":{...}}}.</li>
 *   <li>{@code prepare(String id) -> void}: background copy of the MP3 into the app cache
 *       ({@code studio.mp3}) for the caller's analyzer. Does not run on the UI thread.</li>
 *   <li>{@code thumbnail(String id) -> boolean}: queues a lazy, cached 128 px JPEG cover
 *       extraction. Returns false when the id is unknown or the bounded work queue is full.</li>
 *   <li>{@code removeSong(String id) -> boolean}: persists an exclusion by stable id and
 *       removes the entry from the in-memory library. Never deletes or edits the user's file.
 *       Returns true for a valid id (idempotent); false for a null/empty id.</li>
 *   <li>{@code poll(boolean waitingForTrack) -> String}: returns one JSON message or "". Priority:
 *       prepare results, control results, scan pages (only when waitingForTrack is false),
 *       cover results. Stale scan batches are discarded.</li>
 * </ul>
 *
 * <h2>Stable ids</h2>
 * A song id is the canonical single-document SAF URI
 * {@code content://<authority>/document/<encoded documentId>}. It is the same whether the
 * document was reached through a tree root, a nested root, or ACTION_OPEN_DOCUMENT.
 * prepare(), thumbnail() and removeSong() also accept legacy tree-scoped ids
 * ({@code content://<authority>/tree/<treeId>/document/<documentId>}) and normalize them to
 * the canonical id. Folder roots are stored as tree URIs. Duplicate roots and duplicate songs
 * (including overlaps between roots and picked documents) are deduplicated by stable id.
 *
 * <h2>Scan pages and final signal (backward-compatible)</h2>
 * Intermediate page:
 * <pre>
 * {"scan":true,"first":true|false,"more":true,"items":[item...],
 *  "progress":{"phase":"enumerating"|"metadata","scanned":int,"total":int}}
 * </pre>
 * Final page (also emitted for an empty library):
 * <pre>
 * {"scan":true,"first":true|false,"more":false,"done":true,"items":[item...],
 *  "progress":{"phase":"done","scanned":int,"total":int},
 *  "revoked":[tree URI or song id...]?,"missing":[tree URI or song id...]?}
 * </pre>
 * {@code total} is -1 while enumerating; in the metadata phase and final page it is the number
 * of candidate MP3 files (including excluded ones) and scanned reaches total at done. The
 * original {@code items/first/more} fields remain valid for the existing Studio menu.
 * Progress-only pages carry empty items and {@code more:true}; {@code first:true} still marks
 * the first page of that scan, so clients that reset on first and append non-empty items stay
 * correct. A folder tree that loses its grant is added to {@code revoked} and pruned from the
 * saved roots; a deleted/inaccessible root or picked document is added to {@code missing} and
 * pruned. Pruned roots/documents have their persisted read grant released. Security failures
 * during prepare emit {@code {"denied":true,"id":...}}; missing or deleted songs emit
 * {@code {"error":true,"missing":true,"id":...}}. Unexpected fatal scan failures emit
 * {@code {"scan":true,"done":true,"error":true,"progress":{...}}}.
 *
 * Song item fields:
 * <pre>
 * {"id":stable string, "name":"File Name.mp3", "title":string, "artist":string,
 *  "duration":seconds number (may be 0), "modified":epoch milliseconds (may be 0)}
 * </pre>
 * {@code title} falls back to the filename without .mp3; {@code artist} is "" when absent.
 * Embedded artwork is never decoded by a scan; it is only read on thumbnail()/prepare().
 *
 * Prepare result (existing fields kept, metadata added):
 * <pre>
 * {"path":"/.../cache/studio.mp3","id":id,"title":...,"artist":...,"duration":...,
 *  "modified":...,"cover":"base64 JPEG"?} or {"oversize":true,"id":id} or an error/denied
 * </pre>
 * Cover result: {@code {"thumbnail":id,"cover":"base64 JPEG"?}}.
 */
public class StudioMusic extends GodotPlugin {
    private static final int REQUEST_FOLDER = 7192;
    private static final int REQUEST_SONGS = 7193;
    private static final int PAGE_SIZE = 48;
    private static final int MAX_PAGES = 6;
    private static final int MAX_IMAGES = 16;
    private static final int MAX_COVER_JOBS = 6;
    private static final int COVER_CACHE_SIZE = 96;
    private static final long MAX_PREP_BYTES = 96L * 1024 * 1024;
    private static final String PREFS = "music";
    private static final String KEY_ROOTS = "roots";
    private static final String KEY_SONGS = "songs";
    private static final String KEY_EXCLUDED = "excluded";
    private static final String KEY_METADATA = "metadata";
    private static final String KEY_LEGACY_FOLDER = "folder";
    private static final String[] CHILD_COLUMNS = {
        Document.COLUMN_DOCUMENT_ID,
        Document.COLUMN_DISPLAY_NAME,
        Document.COLUMN_MIME_TYPE,
        Document.COLUMN_LAST_MODIFIED,
        Document.COLUMN_SIZE
    };
    private static final String[] DOCUMENT_COLUMNS = {
        Document.COLUMN_DISPLAY_NAME,
        Document.COLUMN_MIME_TYPE,
        Document.COLUMN_LAST_MODIFIED,
        Document.COLUMN_SIZE
    };

    private static final class Signal {
        final int batch;
        final String json;

        Signal(int batch, String json) {
            this.batch = batch;
            this.json = json;
        }
    }

    private static final class ScanPage {
        final int batch;
        final String json;

        ScanPage(int batch, String json) {
            this.batch = batch;
            this.json = json;
        }
    }

    private static final class Track {
        final String id;
        final Uri uri;
        final String name;
        final String title;
        final String artist;
        final double duration;
        final long modified;
        final long size;

        Track(String id, Uri uri, String name, String title, String artist,
              long durationMs, long modified, long size) {
            this.id = id;
            this.uri = uri;
            this.name = name;
            this.title = title;
            this.artist = artist;
            this.duration = durationMs > 0 ? durationMs / 1000.0 : 0.0;
            this.modified = modified;
            this.size = size;
        }

        String cacheKey() {
            return id + "|" + modified + "|" + size;
        }
    }

    private static final class Candidate {
        final String id;
        final Uri uri;
        final String name;
        final long modified;
        final long size;
        final String source;
        final boolean selectedSong;

        Candidate(String id, Uri uri, String name, long modified, long size,
                  String source, boolean selectedSong) {
            this.id = id;
            this.uri = uri;
            this.name = name;
            this.modified = modified;
            this.size = size;
            this.source = source;
            this.selectedSong = selectedSong;
        }
    }

    private static final class Meta {
        final String title;
        final String artist;
        final long durationMs;

        Meta(String title, String artist, long durationMs) {
            this.title = title == null ? "" : title;
            this.artist = artist == null ? "" : artist;
            this.durationMs = Math.max(0, durationMs);
        }
    }

    private static final class CachedMeta {
        final long modified;
        final long size;
        final String title;
        final String artist;
        final long durationMs;

        CachedMeta(long modified, long size, String title, String artist, long durationMs) {
            this.modified = modified;
            this.size = size;
            this.title = title == null ? "" : title;
            this.artist = artist == null ? "" : artist;
            this.durationMs = durationMs;
        }
    }

    private static final class RootEnumeration {
        boolean revoked;
        boolean missing;
        final List<Candidate> candidates = new ArrayList<>();
    }

    private final class ScanRun {
        final int batch;
        final ConcurrentHashMap<String, Track> next = new ConcurrentHashMap<>();
        final Map<String, CachedMeta> nextCache = new HashMap<>();
        final Set<String> revoked = new LinkedHashSet<>();
        final Set<String> missing = new LinkedHashSet<>();
        boolean published;
        boolean firstPageSent;
        JSONArray pendingItems = new JSONArray();
        int scanned;
        int total = -1;
        String phase = "enumerating";

        ScanRun(int batch) {
            this.batch = batch;
        }
    }

    private final Context context;
    private final Object scanLock = new Object();
    private final Object prefsLock = new Object();
    private final AtomicInteger generation = new AtomicInteger();
    private volatile Map<String, Track> tracks = new ConcurrentHashMap<>();
    private final Set<String> excluded = Collections.newSetFromMap(new ConcurrentHashMap<String, Boolean>());
    private boolean excludedLoaded;
    private volatile boolean destroyed;
    private Future<?> scanFuture;
    private boolean scanActive;
    private volatile String scanPhase = "idle";
    private volatile int scanScanned;
    private volatile int scanTotal = -1;

    private final ExecutorService scanner = Executors.newSingleThreadExecutor(threads("StudioMusic-Scan"));
    private final ExecutorService control = Executors.newSingleThreadExecutor(threads("StudioMusic-Control"));
    private final ExecutorService worker = Executors.newSingleThreadExecutor(threads("StudioMusic-Prepare"));
    private final ExecutorService covers = Executors.newFixedThreadPool(2, threads("StudioMusic-Cover"));
    private final BlockingQueue<ScanPage> pages = new ArrayBlockingQueue<>(MAX_PAGES);
    private final Queue<Signal> prepResults = new ConcurrentLinkedQueue<>();
    private final Queue<Signal> controlResults = new ConcurrentLinkedQueue<>();
    private final BlockingQueue<Signal> images = new ArrayBlockingQueue<>(MAX_IMAGES);
    private final Semaphore slots = new Semaphore(MAX_COVER_JOBS);
    private final Set<String> pendingCovers = Collections.newSetFromMap(new ConcurrentHashMap<String, Boolean>());
    private final Map<String, String> coverCache = Collections.synchronizedMap(
        new LinkedHashMap<String, String>(32, 0.75f, true) {
            @Override
            protected boolean removeEldestEntry(Map.Entry<String, String> eldest) {
                return size() > COVER_CACHE_SIZE;
            }
        });

    public StudioMusic(Godot godot) {
        super(godot);
        context = godot.getActivity().getApplicationContext();
    }

    private static ThreadFactory threads(final String name) {
        return new ThreadFactory() {
            @Override
            public Thread newThread(Runnable runnable) {
                Thread thread = new Thread(runnable, name);
                thread.setDaemon(true);
                return thread;
            }
        };
    }

    @Override
    public String getPluginName() {
        return "StudioMusic";
    }

    @UsedByGodot
    public float density() {
        return context.getResources().getDisplayMetrics().density;
    }

    @UsedByGodot
    public void refresh() {
        Activity activity = getActivity();
        if (activity == null) return;
        activity.runOnUiThread(() -> {
            try {
                Display screen = activity.getWindowManager().getDefaultDisplay();
                Display.Mode mode = screen.getMode();
                float hz = mode.getRefreshRate();
                for (Display.Mode candidate : screen.getSupportedModes()) {
                    if (candidate.getPhysicalWidth() == mode.getPhysicalWidth()
                        && candidate.getPhysicalHeight() == mode.getPhysicalHeight()) {
                        hz = Math.max(hz, candidate.getRefreshRate());
                    }
                }
                WindowManager.LayoutParams params = activity.getWindow().getAttributes();
                params.preferredRefreshRate = hz;
                activity.getWindow().setAttributes(params);
                if (Build.VERSION.SDK_INT >= 35) {
                    activity.getWindow().getDecorView().setRequestedFrameRate(hz);
                }
            } catch (RuntimeException ignored) {
                // Keep the system-selected refresh rate.
            }
        });
    }

    @Override
    public void onMainDestroy() {
        destroyed = true;
        synchronized (scanLock) {
            generation.incrementAndGet();
            if (scanFuture != null) {
                scanFuture.cancel(true);
                scanFuture = null;
            }
            scanActive = false;
            drainPages();
        }
        scanner.shutdownNow();
        control.shutdownNow();
        worker.shutdownNow();
        covers.shutdownNow();
        prepResults.clear();
        controlResults.clear();
        images.clear();
        pendingCovers.clear();
        super.onMainDestroy();
    }

    @UsedByGodot
    public String poll(boolean waitingForTrack) {
        int current = generation.get();
        Signal signal = prepResults.poll();
        if (signal != null) return signal.json;

        signal = pollControl(current);
        if (signal != null) return signal.json;

        if (!waitingForTrack) {
            ScanPage page;
            while ((page = pages.poll()) != null) {
                if (page.batch == current) return page.json;
            }
        }

        signal = images.poll();
        if (signal != null) return signal.json;
        return "";
    }

    private Signal pollControl(int current) {
        Signal signal;
        while ((signal = controlResults.poll()) != null) {
            if (signal.batch == 0 || signal.batch == current) return signal;
        }
        return null;
    }

    @UsedByGodot
    public void choose() {
        Activity activity = getActivity();
        if (activity == null) {
            error();
            return;
        }
        activity.runOnUiThread(() -> {
            if (destroyed) return;
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION
                | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
            try {
                activity.startActivityForResult(intent, REQUEST_FOLDER);
            } catch (RuntimeException e) {
                error();
            }
        });
    }

    @UsedByGodot
    public void pickSongs() {
        Activity activity = getActivity();
        if (activity == null) {
            error();
            return;
        }
        activity.runOnUiThread(() -> {
            if (destroyed) return;
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.setType("audio/mpeg");
            intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION
                | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
            try {
                activity.startActivityForResult(intent, REQUEST_SONGS);
            } catch (RuntimeException e) {
                error();
            }
        });
    }

    @Override
    public void onMainActivityResult(int request, int code, Intent data) {
        if (request != REQUEST_FOLDER && request != REQUEST_SONGS) return;
        if (code != Activity.RESULT_OK || data == null) {
            addControl(0, "{\"cancelled\":true}");
            return;
        }
        if (request == REQUEST_FOLDER) {
            submitControl(() -> handleFolderResult(data));
        } else {
            submitControl(() -> handleSongsResult(data));
        }
    }

    private void submitControl(Runnable task) {
        if (destroyed) return;
        try {
            control.execute(task);
        } catch (RejectedExecutionException e) {
            error();
        }
    }

    private void handleFolderResult(Intent data) {
        try {
            Uri root = data.getData();
            if (root == null) {
                denied();
                return;
            }
            context.getContentResolver().takePersistableUriPermission(
                root, Intent.FLAG_GRANT_READ_URI_PERMISSION);
            String rootString = root.toString();
            synchronized (prefsLock) {
                List<String> roots = normalizeRoots(readListLocked(KEY_ROOTS));
                String legacy = prefs().getString(KEY_LEGACY_FOLDER, null);
                if (legacy != null) {
                    legacy = legacy.trim();
                    if (!legacy.isEmpty() && !containsRootKey(roots, treeRootKey(legacy))) {
                        roots.add(legacy);
                    }
                }
                if (!containsRootKey(roots, treeRootKey(rootString))) {
                    roots.add(rootString);
                }
                writeListLocked(KEY_ROOTS, roots);
                prefs().edit().putString(KEY_LEGACY_FOLDER, rootString).apply();
            }
            restore();
        } catch (Exception e) {
            denied();
        }
    }

    private void handleSongsResult(Intent data) {
        try {
            List<Uri> picked = new ArrayList<>();
            Set<String> seen = new HashSet<>();
            ClipData clip = data.getClipData();
            if (clip != null) {
                for (int i = 0; i < clip.getItemCount(); i++) {
                    Uri uri = clip.getItemAt(i).getUri();
                    if (uri != null && seen.add(uri.toString())) picked.add(uri);
                }
            }
            Uri single = data.getData();
            if (single != null && seen.add(single.toString())) picked.add(single);
            if (picked.isEmpty()) {
                denied();
                return;
            }

            ContentResolver resolver = context.getContentResolver();
            List<String> acceptedRaw = new ArrayList<>();
            List<String> acceptedIds = new ArrayList<>();
            for (Uri uri : picked) {
                if (!ContentResolver.SCHEME_CONTENT.equals(uri.getScheme())) continue;
                String raw = uri.toString();
                String id = normalizeId(raw);
                if (id == null) continue;
                try {
                    resolver.takePersistableUriPermission(
                        uri, Intent.FLAG_GRANT_READ_URI_PERMISSION);
                } catch (SecurityException e) {
                    continue;
                }
                if (!acceptedRaw.contains(raw)) {
                    acceptedRaw.add(raw);
                    acceptedIds.add(id);
                }
            }
            if (acceptedRaw.isEmpty()) {
                denied();
                return;
            }

            synchronized (prefsLock) {
                List<String> songs = normalizeSongs(readListLocked(KEY_SONGS));
                Set<String> keys = new HashSet<>();
                for (String song : songs) {
                    String key = normalizeId(song);
                    if (key != null) keys.add(key);
                }
                for (String raw : acceptedRaw) {
                    String id = normalizeId(raw);
                    if (id != null && keys.add(id)) songs.add(raw);
                }
                writeListLocked(KEY_SONGS, songs);

                ensureExcludedLoadedLocked();
                boolean changed = false;
                for (String id : acceptedIds) {
                    if (excluded.remove(id)) changed = true;
                }
                if (changed) persistExcludedLocked();
            }
            restore();
        } catch (Exception e) {
            denied();
        }
    }

    private SharedPreferences prefs() {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    private void error() {
        addControl(0, "{\"error\":true}");
    }

    private void denied() {
        addControl(0, "{\"denied\":true}");
    }

    private void addControl(int batch, String json) {
        if (!destroyed) controlResults.add(new Signal(batch, json));
    }

    private List<String> readListLocked(String key) {
        List<String> out = new ArrayList<>();
        String raw = prefs().getString(key, null);
        if (raw == null || raw.isEmpty()) return out;
        try {
            JSONArray array = new JSONArray(raw);
            for (int i = 0; i < array.length(); i++) {
                if (array.isNull(i)) continue;
                String value = array.optString(i, null);
                if (value != null && !value.isEmpty()) out.add(value);
            }
        } catch (Exception ignored) {
            out.clear();
        }
        return out;
    }

    private void writeListLocked(String key, Collection<String> values) {
        JSONArray array = new JSONArray();
        for (String value : values) {
            if (value != null && !value.isEmpty()) array.put(value);
        }
        prefs().edit().putString(key, array.toString()).apply();
    }

    private void ensureExcludedLoadedLocked() {
        if (excludedLoaded) return;
        excluded.clear();
        for (String raw : readListLocked(KEY_EXCLUDED)) {
            String id = normalizeId(raw);
            if (id != null) excluded.add(id);
        }
        excludedLoaded = true;
    }

    private void persistExcludedLocked() {
        List<String> values = new ArrayList<>(excluded);
        Collections.sort(values);
        writeListLocked(KEY_EXCLUDED, values);
    }

    private static List<String> normalizeRoots(List<String> input) {
        List<String> out = new ArrayList<>();
        Set<String> keys = new HashSet<>();
        for (String raw : input) {
            if (raw == null) continue;
            String value = raw.trim();
            if (value.isEmpty()) continue;
            if (keys.add(treeRootKey(value))) out.add(value);
        }
        return out;
    }

    private static List<String> normalizeSongs(List<String> input) {
        List<String> out = new ArrayList<>();
        Set<String> keys = new HashSet<>();
        for (String raw : input) {
            if (raw == null) continue;
            String value = raw.trim();
            if (value.isEmpty()) continue;
            String key = normalizeId(value);
            if (key == null) key = value;
            if (keys.add(key)) out.add(value);
        }
        return out;
    }

    private static boolean containsRootKey(List<String> roots, String key) {
        for (String root : roots) {
            if (treeRootKey(root).equals(key)) return true;
        }
        return false;
    }

    private static String treeRootKey(String raw) {
        try {
            Uri uri = Uri.parse(raw);
            List<String> segments = uri.getPathSegments();
            if (uri.getAuthority() != null && segments.size() >= 2
                && "tree".equals(segments.get(0))) {
                String treeId = DocumentsContract.getTreeDocumentId(uri);
                return "tree|" + uri.getAuthority() + "|" + treeId;
            }
        } catch (RuntimeException ignored) {
            // Fall through to the raw key.
        }
        return "uri|" + raw;
    }

    private static String stableId(String authority, String documentId) {
        if (authority == null || documentId == null || documentId.isEmpty()) return null;
        try {
            return DocumentsContract.buildDocumentUri(authority, documentId).toString();
        } catch (RuntimeException e) {
            return null;
        }
    }

    private static String normalizeId(String raw) {
        if (raw == null) return null;
        String value = raw.trim();
        if (value.isEmpty()) return null;
        try {
            Uri uri = Uri.parse(value);
            String authority = uri.getAuthority();
            if (authority == null) return value;
            List<String> segments = uri.getPathSegments();
            String documentId = null;
            if (segments.size() >= 2 && "document".equals(segments.get(0))) {
                documentId = segments.get(1);
            } else if (segments.size() >= 4 && "tree".equals(segments.get(0))
                && "document".equals(segments.get(2))) {
                documentId = segments.get(3);
            }
            if (documentId != null && !documentId.isEmpty()) {
                String id = stableId(authority, documentId);
                if (id != null) return id;
            }
        } catch (RuntimeException ignored) {
            // Keep the raw value when it is not a document URI.
        }
        return value;
    }

    private static boolean isMp3Name(String name) {
        return name != null && name.length() > 4
            && name.toLowerCase(Locale.ROOT).endsWith(".mp3");
    }

    private static String basename(String name) {
        if (name == null) return "";
        int dot = name.lastIndexOf('.');
        return dot > 0 ? name.substring(0, dot) : name;
    }

    @UsedByGodot
    public void restore() {
        final int batch;
        synchronized (scanLock) {
            batch = generation.incrementAndGet();
            if (scanFuture != null) {
                scanFuture.cancel(true);
                scanFuture = null;
            }
            drainPages();
            images.clear();
            scanActive = true;
            scanPhase = "enumerating";
            scanScanned = 0;
            scanTotal = -1;
            try {
                scanFuture = scanner.submit(() -> {
                    try {
                        runScan(batch);
                    } catch (Exception e) {
                        if (isCurrent(batch)) {
                            drainPages();
                            addControl(batch,
                                scanControlJson("error", scanScanned, scanTotal, "failed"));
                        }
                    } finally {
                        markScanDone(batch);
                    }
                });
            } catch (RejectedExecutionException e) {
                scanActive = false;
                scanFuture = null;
                if (!destroyed) addControl(batch, scanControlJson("error", 0, -1, "failed"));
            }
        }
    }

    @UsedByGodot
    public void cancelScan() {
        Signal out = null;
        synchronized (scanLock) {
            boolean active = scanActive;
            int batch = generation.incrementAndGet();
            if (scanFuture != null) {
                scanFuture.cancel(true);
                scanFuture = null;
            }
            drainPages();
            scanActive = false;
            scanPhase = "cancelled";
            if (active) {
                out = new Signal(batch,
                    scanControlJson("cancelled", scanScanned, scanTotal, "cancelled"));
            }
        }
        if (out != null) addControl(out.batch, out.json);
    }

    private String scanControlJson(String kind, int scanned, int total, String phase) {
        try {
            JSONObject progress = new JSONObject();
            progress.put("phase", phase);
            progress.put("scanned", Math.max(0, scanned));
            progress.put("total", total);
            JSONObject object = new JSONObject();
            object.put("scan", true);
            object.put("done", true);
            object.put(kind, true);
            object.put("progress", progress);
            return object.toString();
        } catch (JSONException e) {
            return "{\"" + kind + "\":true}";
        }
    }

    private void markScanDone(int batch) {
        synchronized (scanLock) {
            if (generation.get() == batch) {
                scanActive = false;
                scanFuture = null;
                scanPhase = "idle";
            }
        }
    }

    private void drainPages() {
        pages.clear();
    }

    private boolean isCurrent(int batch) {
        return !destroyed && generation.get() == batch;
    }

    private void updateProgress(ScanRun run) {
        scanPhase = run.phase;
        scanScanned = run.scanned;
        scanTotal = run.total;
    }

    private JSONObject progressJson(ScanRun run) throws JSONException {
        JSONObject progress = new JSONObject();
        progress.put("phase", run.phase);
        progress.put("scanned", run.scanned);
        progress.put("total", run.total);
        return progress;
    }

    private JSONArray stringArray(Collection<String> values) {
        JSONArray array = new JSONArray();
        for (String value : values) array.put(value);
        return array;
    }

    private void publish(ScanRun run) {
        if (run.published) return;
        tracks = run.next;
        run.published = true;
    }

    private boolean sendScanPage(ScanRun run, JSONArray items, boolean more, boolean done)
        throws JSONException {
        if (!isCurrent(run.batch)) return false;
        publish(run);
        JSONObject page = new JSONObject();
        page.put("scan", true);
        page.put("items", items);
        page.put("first", !run.firstPageSent);
        page.put("more", more);
        if (done) {
            page.put("done", true);
            if (!run.revoked.isEmpty()) page.put("revoked", stringArray(run.revoked));
            if (!run.missing.isEmpty()) page.put("missing", stringArray(run.missing));
        }
        page.put("progress", progressJson(run));
        run.firstPageSent = true;
        return offerPage(run.batch, page.toString());
    }

    private boolean offerPage(int batch, String json) {
        if (!isCurrent(batch)) return false;
        try {
            while (!pages.offer(new ScanPage(batch, json), 200, TimeUnit.MILLISECONDS)) {
                if (!isCurrent(batch)) return false;
            }
            return true;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return false;
        }
    }

    private JSONObject itemJson(Track track) throws JSONException {
        JSONObject item = new JSONObject();
        item.put("id", track.id);
        item.put("source", track.uri.toString());
        item.put("name", track.name);
        item.put("title", track.title);
        item.put("artist", track.artist);
        item.put("duration", track.duration);
        item.put("modified", track.modified);
        return item;
    }

    private void runScan(int batch) throws Exception {
        Thread.interrupted();
        ScanRun run = new ScanRun(batch);
        List<String> roots;
        List<String> songs;
        Map<String, CachedMeta> cache;
        synchronized (prefsLock) {
            ensureExcludedLoadedLocked();
            roots = normalizeRoots(readListLocked(KEY_ROOTS));
            String legacy = prefs().getString(KEY_LEGACY_FOLDER, null);
            if (legacy != null) {
                legacy = legacy.trim();
                if (!legacy.isEmpty() && !containsRootKey(roots, treeRootKey(legacy))) {
                    roots.add(legacy);
                    writeListLocked(KEY_ROOTS, roots);
                }
            }
            songs = normalizeSongs(readListLocked(KEY_SONGS));
            cache = readMetaCacheLocked();
        }
        if (!isCurrent(batch)) return;

        if (roots.isEmpty() && songs.isEmpty()) {
            run.phase = "done";
            run.scanned = 0;
            run.total = 0;
            updateProgress(run);
            sendScanPage(run, new JSONArray(), false, true);
            return;
        }

        run.phase = "enumerating";
        run.scanned = 0;
        run.total = -1;
        updateProgress(run);
        if (!sendScanPage(run, new JSONArray(), true, false)) return;

        LinkedHashMap<String, Candidate> candidates = new LinkedHashMap<>();
        int[] docsSeen = {0};
        long[] lastProgress = {System.nanoTime()};

        for (String rootString : roots) {
            if (!isCurrent(batch)) return;
            RootEnumeration result = enumerateRoot(run, rootString, docsSeen, lastProgress);
            if (result == null) return;
            if (result.revoked) {
                run.revoked.add(rootString);
                removeRootFromPrefs(rootString);
                continue;
            }
            if (result.missing) {
                run.missing.add(rootString);
                removeRootFromPrefs(rootString);
                continue;
            }
            for (Candidate candidate : result.candidates) {
                if (!candidates.containsKey(candidate.id)) {
                    candidates.put(candidate.id, candidate);
                }
            }
        }

        for (String songString : songs) {
            if (!isCurrent(batch)) return;
            String id = normalizeId(songString);
            Uri songUri;
            try {
                songUri = Uri.parse(songString);
            } catch (RuntimeException e) {
                run.missing.add(songString);
                removeSongFromPrefs(songString);
                continue;
            }
            if (id == null || songUri.getAuthority() == null) {
                run.missing.add(songString);
                removeSongFromPrefs(songString);
                continue;
            }
            try {
                boolean found = false;
                try (Cursor cursor = context.getContentResolver().query(
                    songUri, DOCUMENT_COLUMNS, null, null, null)) {
                    if (cursor != null && cursor.moveToFirst()) {
                        found = true;
                        int nameIndex = cursor.getColumnIndex(Document.COLUMN_DISPLAY_NAME);
                        int mimeIndex = cursor.getColumnIndex(Document.COLUMN_MIME_TYPE);
                        int modifiedIndex = cursor.getColumnIndex(Document.COLUMN_LAST_MODIFIED);
                        int sizeIndex = cursor.getColumnIndex(Document.COLUMN_SIZE);
                        String name = nameIndex >= 0 && !cursor.isNull(nameIndex)
                            ? cursor.getString(nameIndex) : null;
                        String mime = mimeIndex >= 0 && !cursor.isNull(mimeIndex)
                            ? cursor.getString(mimeIndex) : null;
                        long modified = modifiedIndex >= 0 && !cursor.isNull(modifiedIndex)
                            ? cursor.getLong(modifiedIndex) : 0;
                        long size = sizeIndex >= 0 && !cursor.isNull(sizeIndex)
                            ? cursor.getLong(sizeIndex) : -1;
                        if (Document.MIME_TYPE_DIR.equals(mime) || !isMp3Name(name)) {
                            run.missing.add(id);
                            removeSongFromPrefs(songString);
                        } else if (!candidates.containsKey(id)) {
                            candidates.put(id, new Candidate(
                                id, songUri, name, modified, size, songString, true));
                        }
                    }
                }
                if (!found) {
                    run.missing.add(id);
                    removeSongFromPrefs(songString);
                }
            } catch (SecurityException e) {
                run.revoked.add(id);
                removeSongFromPrefs(songString);
            } catch (RuntimeException e) {
                run.missing.add(id);
                removeSongFromPrefs(songString);
            }
        }

        if (!isCurrent(batch)) return;
        run.phase = "metadata";
        run.total = candidates.size();
        run.scanned = 0;
        updateProgress(run);
        lastProgress[0] = System.nanoTime();

        for (Candidate candidate : candidates.values()) {
            if (!isCurrent(batch)) return;
            if (excluded.contains(candidate.id)) {
                run.scanned++;
                continue;
            }
            CachedMeta cached = cache.get(candidate.id);
            Meta meta;
            if (cacheMatches(candidate, cached)) {
                meta = new Meta(cached.title, cached.artist, cached.durationMs);
                run.nextCache.put(candidate.id, cached);
            } else {
                try {
                    meta = extractMeta(candidate.uri);
                } catch (SecurityException e) {
                    if (candidate.selectedSong) {
                        run.revoked.add(candidate.id);
                        removeSongFromPrefs(candidate.source);
                    } else {
                        run.revoked.add(candidate.source);
                        removeRootFromPrefs(candidate.source);
                    }
                    run.scanned++;
                    continue;
                }
                CachedMeta entry = new CachedMeta(
                    candidate.modified, candidate.size,
                    meta.title, meta.artist, meta.durationMs);
                run.nextCache.put(candidate.id, entry);
            }
            if (excluded.contains(candidate.id)) {
                run.scanned++;
                continue;
            }

            String title = meta.title.trim().isEmpty()
                ? basename(candidate.name) : meta.title.trim();
            String artist = meta.artist.trim();
            Track track = new Track(
                candidate.id, candidate.uri, candidate.name, title, artist,
                meta.durationMs, candidate.modified, candidate.size);
            run.next.put(track.id, track);
            run.pendingItems.put(itemJson(track));
            run.scanned++;
            updateProgress(run);

            if (run.pendingItems.length() >= PAGE_SIZE) {
                if (!sendScanPage(run, run.pendingItems, true, false)) return;
                run.pendingItems = new JSONArray();
                lastProgress[0] = System.nanoTime();
            } else {
                long now = System.nanoTime();
                if (now - lastProgress[0] >= 450_000_000L) {
                    lastProgress[0] = now;
                    if (!sendScanPage(run, new JSONArray(), true, false)) return;
                }
            }
        }

        if (!isCurrent(batch)) return;
        synchronized (prefsLock) {
            writeMetaCacheLocked(run.nextCache);
        }
        run.phase = "done";
        run.total = candidates.size();
        run.scanned = run.total;
        updateProgress(run);
        sendScanPage(run, run.pendingItems, false, true);
        run.pendingItems = new JSONArray();
    }

    private static boolean cacheMatches(Candidate candidate, CachedMeta cached) {
        if (cached == null) return false;
        if (candidate.modified <= 0 && candidate.size < 0) return false;
        return cached.modified == candidate.modified && cached.size == candidate.size;
    }

    private RootEnumeration enumerateRoot(ScanRun run, String rootString,
                                          int[] docsSeen, long[] lastProgress) throws Exception {
        RootEnumeration out = new RootEnumeration();
        Uri root;
        String rootId;
        try {
            root = Uri.parse(rootString);
            if (root.getAuthority() == null) {
                out.missing = true;
                return out;
            }
            rootId = DocumentsContract.getTreeDocumentId(root);
        } catch (RuntimeException e) {
            out.missing = true;
            return out;
        }

        LinkedHashMap<String, Candidate> local = new LinkedHashMap<>();
        ArrayDeque<String> dirs = new ArrayDeque<>();
        Set<String> seenDirs = new HashSet<>();
        dirs.add(rootId);
        boolean rootRevoked = false;
        boolean rootMissing = false;

        while (!dirs.isEmpty()) {
            if (!isCurrent(run.batch)) return null;
            String dir = dirs.removeFirst();
            if (!seenDirs.add(dir)) continue;
            boolean isRootDir = dir.equals(rootId);
            Uri children;
            try {
                children = DocumentsContract.buildChildDocumentsUriUsingTree(root, dir);
            } catch (RuntimeException e) {
                if (isRootDir) {
                    rootMissing = true;
                    break;
                }
                continue;
            }
            try (Cursor cursor = context.getContentResolver().query(
                children, CHILD_COLUMNS, null, null, null)) {
                if (cursor == null) {
                    if (isRootDir) {
                        rootMissing = true;
                        break;
                    }
                    continue;
                }
                int idIndex = cursor.getColumnIndex(Document.COLUMN_DOCUMENT_ID);
                int nameIndex = cursor.getColumnIndex(Document.COLUMN_DISPLAY_NAME);
                int mimeIndex = cursor.getColumnIndex(Document.COLUMN_MIME_TYPE);
                if (idIndex < 0 || nameIndex < 0 || mimeIndex < 0) {
                    if (isRootDir) {
                        rootMissing = true;
                        break;
                    }
                    continue;
                }
                int modifiedIndex = cursor.getColumnIndex(Document.COLUMN_LAST_MODIFIED);
                int sizeIndex = cursor.getColumnIndex(Document.COLUMN_SIZE);
                while (cursor.moveToNext()) {
                    if (!isCurrent(run.batch)) return null;
                    docsSeen[0]++;
                    if (!maybeEnumerationProgress(run, docsSeen[0], lastProgress)) return null;
                    String docId = cursor.isNull(idIndex) ? null : cursor.getString(idIndex);
                    if (docId == null || docId.isEmpty()) continue;
                    String name = cursor.isNull(nameIndex) ? null : cursor.getString(nameIndex);
                    String mime = cursor.isNull(mimeIndex) ? null : cursor.getString(mimeIndex);
                    if (Document.MIME_TYPE_DIR.equals(mime)) {
                        dirs.addLast(docId);
                        continue;
                    }
                    if (!isMp3Name(name)) continue;
                    long modified = modifiedIndex >= 0 && !cursor.isNull(modifiedIndex)
                        ? cursor.getLong(modifiedIndex) : 0;
                    long size = sizeIndex >= 0 && !cursor.isNull(sizeIndex)
                        ? cursor.getLong(sizeIndex) : -1;
                    String id = stableId(root.getAuthority(), docId);
                    if (id == null) continue;
                    Uri uri;
                    try {
                        uri = DocumentsContract.buildDocumentUriUsingTree(root, docId);
                    } catch (RuntimeException e) {
                        continue;
                    }
                    if (!local.containsKey(id)) {
                        local.put(id, new Candidate(
                            id, uri, name, modified, size, rootString, false));
                    }
                }
            } catch (SecurityException e) {
                rootRevoked = true;
                break;
            } catch (RuntimeException e) {
                if (isRootDir) {
                    rootMissing = true;
                    break;
                }
            }
        }

        if (rootRevoked) {
            out.revoked = true;
            return out;
        }
        if (rootMissing) {
            out.missing = true;
            return out;
        }
        out.candidates.addAll(local.values());
        return out;
    }

    private boolean maybeEnumerationProgress(ScanRun run, int docs, long[] lastProgress)
        throws JSONException {
        long now = System.nanoTime();
        if (docs <= 0 || now - lastProgress[0] < 450_000_000L) return true;
        lastProgress[0] = now;
        run.phase = "enumerating";
        run.scanned = docs;
        run.total = -1;
        updateProgress(run);
        return sendScanPage(run, new JSONArray(), true, false);
    }

    private Meta extractMeta(Uri uri) throws SecurityException {
        MediaMetadataRetriever retriever = new MediaMetadataRetriever();
        try {
            retriever.setDataSource(context, uri);
            String title = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE);
            String artist = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST);
            if (artist == null || artist.trim().isEmpty()) {
                artist = retriever.extractMetadata(
                    MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST);
            }
            String duration = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION);
            long durationMs = 0;
            if (duration != null) {
                try {
                    durationMs = Long.parseLong(duration.trim());
                } catch (NumberFormatException ignored) {
                    durationMs = 0;
                }
            }
            return new Meta(title, artist, durationMs);
        } catch (SecurityException e) {
            throw e;
        } catch (Exception e) {
            return new Meta("", "", 0);
        } finally {
            try {
                retriever.release();
            } catch (Exception ignored) {
                // Nothing else to release.
            }
        }
    }

    private void removeRootFromPrefs(String rootString) {
        String key = treeRootKey(rootString);
        Set<String> released = new LinkedHashSet<>();
        synchronized (prefsLock) {
            List<String> roots = normalizeRoots(readListLocked(KEY_ROOTS));
            boolean changed = false;
            for (int i = roots.size() - 1; i >= 0; i--) {
                if (treeRootKey(roots.get(i)).equals(key)) {
                    released.add(roots.remove(i));
                    changed = true;
                }
            }
            if (changed) writeListLocked(KEY_ROOTS, roots);
            String legacy = prefs().getString(KEY_LEGACY_FOLDER, null);
            if (legacy != null && treeRootKey(legacy).equals(key)) {
                prefs().edit().remove(KEY_LEGACY_FOLDER).apply();
                released.add(legacy);
            }
        }
        for (String raw : released) releaseRead(raw);
    }

    private void removeSongFromPrefs(String songString) {
        String id = normalizeId(songString);
        if (id == null) return;
        Set<String> released = new LinkedHashSet<>();
        synchronized (prefsLock) {
            List<String> songs = normalizeSongs(readListLocked(KEY_SONGS));
            boolean changed = false;
            for (int i = songs.size() - 1; i >= 0; i--) {
                if (id.equals(normalizeId(songs.get(i)))) {
                    released.add(songs.remove(i));
                    changed = true;
                }
            }
            if (changed) writeListLocked(KEY_SONGS, songs);
        }
        for (String raw : released) releaseRead(raw);
    }

    private void releaseRead(String raw) {
        if (raw == null || raw.isEmpty()) return;
        try {
            context.getContentResolver().releasePersistableUriPermission(
                Uri.parse(raw), Intent.FLAG_GRANT_READ_URI_PERMISSION);
        } catch (RuntimeException ignored) {
            // The grant may already be gone.
        }
    }

    private Map<String, CachedMeta> readMetaCacheLocked() {
        LinkedHashMap<String, CachedMeta> out = new LinkedHashMap<>();
        String raw = prefs().getString(KEY_METADATA, null);
        if (raw == null || raw.isEmpty()) return out;
        try {
            JSONObject root = new JSONObject(raw);
            Iterator<String> keys = root.keys();
            while (keys.hasNext()) {
                String id = keys.next();
                JSONObject entry = root.optJSONObject(id);
                if (entry == null) continue;
                String title = entry.isNull("t") ? "" : entry.optString("t", "");
                String artist = entry.isNull("a") ? "" : entry.optString("a", "");
                out.put(id, new CachedMeta(
                    entry.optLong("m", 0), entry.optLong("s", -1),
                    title, artist, entry.optLong("d", 0)));
            }
        } catch (Exception ignored) {
            out.clear();
        }
        return out;
    }

    private void writeMetaCacheLocked(Map<String, CachedMeta> cache) throws JSONException {
        JSONObject root = new JSONObject();
        for (Map.Entry<String, CachedMeta> pair : cache.entrySet()) {
            CachedMeta value = pair.getValue();
            JSONObject entry = new JSONObject();
            entry.put("m", value.modified);
            entry.put("s", value.size);
            entry.put("t", value.title);
            entry.put("a", value.artist);
            entry.put("d", value.durationMs);
            root.put(pair.getKey(), entry);
        }
        prefs().edit().putString(KEY_METADATA, root.toString()).apply();
    }

    @UsedByGodot
    public void prepare(String id) {
        final String key = normalizeId(id);
        if (key == null) {
            addControl(0, "{\"error\":true}");
            return;
        }
        if (destroyed) return;
        try {
            worker.execute(() -> prepareTask(key));
        } catch (RejectedExecutionException e) {
            addPrep(prepErrorJson("error", key, null));
        }
    }

    private void prepareTask(String id) {
        Track track = tracks.get(id);
        if (track == null) {
            addPrep(prepErrorJson("error", id, "missing"));
            return;
        }
        InputStream source;
        try {
            source = context.getContentResolver().openInputStream(track.uri);
        } catch (SecurityException e) {
            addPrep(prepErrorJson("denied", id, null));
            return;
        } catch (FileNotFoundException e) {
            addPrep(prepErrorJson("error", id, "missing"));
            return;
        } catch (Exception e) {
            addPrep(prepErrorJson("error", id, null));
            return;
        }
        if (source == null) {
            addPrep(prepErrorJson("error", id, "missing"));
            return;
        }

        File cacheDir = context.getCacheDir();
        File outFile = new File(cacheDir, "studio.mp3");
        File partFile = new File(cacheDir, "studio.mp3.part");
        long total = 0;
        boolean oversize = false;
        boolean aborted = false;
        try (InputStream in = source; OutputStream out = new FileOutputStream(partFile)) {
            byte[] chunk = new byte[65536];
            int count;
            while ((count = in.read(chunk)) != -1) {
                if (total + count > MAX_PREP_BYTES) {
                    oversize = true;
                    break;
                }
                total += count;
                out.write(chunk, 0, count);
                if (destroyed || excluded.contains(id)) {
                    aborted = true;
                    break;
                }
            }
        } catch (SecurityException e) {
            safeDelete(partFile);
            addPrep(prepErrorJson("denied", id, null));
            return;
        } catch (Exception e) {
            safeDelete(partFile);
            addPrep(prepErrorJson("error", id, null));
            return;
        }
        if (oversize) {
            safeDelete(partFile);
            addPrep(prepErrorJson("oversize", id, null));
            return;
        }
        if (aborted) {
            safeDelete(partFile);
            if (!destroyed) addPrep(prepErrorJson("error", id, "missing"));
            return;
        }
        if (destroyed) {
            safeDelete(partFile);
            return;
        }
        if (excluded.contains(id)) {
            safeDelete(partFile);
            addPrep(prepErrorJson("error", id, "missing"));
            return;
        }
        try {
            if (!partFile.renameTo(outFile)) {
                if (outFile.exists() && !outFile.delete()) throw new IOException();
                if (!partFile.renameTo(outFile)) throw new IOException();
            }
        } catch (Exception e) {
            safeDelete(partFile);
            addPrep(prepErrorJson("error", id, null));
            return;
        }

        try {
            JSONObject data = new JSONObject();
            data.put("path", outFile.getAbsolutePath());
            data.put("id", track.id);
            data.put("title", track.title);
            data.put("artist", track.artist);
            data.put("duration", track.duration);
            data.put("modified", track.modified);
            try {
                extractArt(Uri.fromFile(outFile), data);
            } catch (Exception ignored) {
                // Audio can still be analyzed without cover art.
            }
            String cover = data.optString("cover", "");
            JSONObject thumb = new JSONObject();
            thumb.put("thumbnail", track.id);
            if (!cover.isEmpty()) thumb.put("cover", cover);
            putCoverCache(track.cacheKey(), thumb.toString());
            addPrep(data.toString());
        } catch (Exception e) {
            addPrep(prepErrorJson("error", id, null));
        }
    }

    private void addPrep(String json) {
        if (!destroyed) prepResults.add(new Signal(0, json));
    }

    private String prepErrorJson(String kind, String id, String reason) {
        try {
            JSONObject object = new JSONObject();
            object.put(kind, true);
            if ("error".equals(kind)) object.put("error", true);
            if (id != null) object.put("id", id);
            if (reason != null) object.put("reason", reason);
            if ("missing".equals(reason)) object.put("missing", true);
            return object.toString();
        } catch (JSONException e) {
            return "{\"" + kind + "\":true}";
        }
    }

    private static void safeDelete(File file) {
        try {
            if (file != null && file.exists()) file.delete();
        } catch (RuntimeException ignored) {
            // Best-effort cache cleanup.
        }
    }

    @UsedByGodot
    public boolean thumbnail(String id) {
        String key = normalizeId(id);
        if (key == null || destroyed) return false;
        Track track = tracks.get(key);
        if (track == null || excluded.contains(key)) return false;
        String cacheKey = track.cacheKey();
        String cached = coverCache.get(cacheKey);
        if (cached != null) {
            return images.offer(new Signal(0, cached));
        }
        if (!pendingCovers.add(cacheKey)) return true;
        if (!slots.tryAcquire()) {
            pendingCovers.remove(cacheKey);
            return false;
        }
        try {
            covers.execute(() -> {
                try {
                    if (destroyed) return;
                    JSONObject data = new JSONObject();
                    data.put("thumbnail", key);
                    try {
                        extractArt(track.uri, data);
                    } catch (Exception ignored) {
                        // A missing cover is still a valid reply.
                    }
                    String json = data.toString();
                    putCoverCache(cacheKey, json);
                    long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
                    while (!destroyed) {
                        long remaining = deadline - System.nanoTime();
                        if (remaining <= 0) break;
                        try {
                            if (images.offer(new Signal(0, json),
                                Math.min(remaining, 200_000_000L), TimeUnit.NANOSECONDS)) {
                                break;
                            }
                        } catch (InterruptedException e) {
                            Thread.currentThread().interrupt();
                            break;
                        }
                    }
                } catch (Exception ignored) {
                    // Cover extraction is best effort.
                } finally {
                    pendingCovers.remove(cacheKey);
                    slots.release();
                }
            });
            return true;
        } catch (RejectedExecutionException e) {
            pendingCovers.remove(cacheKey);
            slots.release();
            return false;
        }
    }

    private void putCoverCache(String key, String json) {
        if (key != null && json != null) coverCache.put(key, json);
    }

    private void extractArt(Uri uri, JSONObject data) throws Exception {
        MediaMetadataRetriever retriever = new MediaMetadataRetriever();
        Bitmap bitmap = null;
        try {
            retriever.setDataSource(context, uri);
            byte[] art = retriever.getEmbeddedPicture();
            if (art == null || art.length == 0 || art.length > 16 * 1024 * 1024) return;
            BitmapFactory.Options options = new BitmapFactory.Options();
            options.inJustDecodeBounds = true;
            BitmapFactory.decodeByteArray(art, 0, art.length, options);
            if (options.outWidth <= 0 || options.outHeight <= 0) return;
            options.inJustDecodeBounds = false;
            options.inSampleSize = 1;
            while (Math.max(options.outWidth, options.outHeight) / options.inSampleSize > 128) {
                options.inSampleSize *= 2;
            }
            bitmap = BitmapFactory.decodeByteArray(art, 0, art.length, options);
            if (bitmap != null) {
                ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                bitmap.compress(Bitmap.CompressFormat.JPEG, 82, bytes);
                data.put("cover", Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP));
            }
        } catch (OutOfMemoryError ignored) {
            // Artwork is optional; never crash the plugin for a huge image.
        } finally {
            if (bitmap != null) {
                try {
                    bitmap.recycle();
                } catch (Exception ignored) {
                    // Already recycled.
                }
            }
            try {
                retriever.release();
            } catch (Exception ignored) {
                // Nothing else to release.
            }
        }
    }

    @UsedByGodot
    public boolean removeSong(String id) {
        String key = normalizeId(id);
        if (key == null) return false;
        synchronized (prefsLock) {
            ensureExcludedLoadedLocked();
            boolean changed = excluded.add(key);
            if (changed) persistExcludedLocked();
        }
        Map<String, Track> snapshot = tracks;
        snapshot.remove(key);
        return true;
    }
}
