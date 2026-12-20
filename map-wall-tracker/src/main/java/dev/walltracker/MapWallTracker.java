package dev.walltracker;

import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;
import org.bukkit.Bukkit;
import org.bukkit.command.Command;
import org.bukkit.command.CommandSender;
import org.bukkit.command.TabExecutor;
import org.bukkit.configuration.file.FileConfiguration;
import org.bukkit.entity.Entity;
import org.bukkit.entity.ItemFrame;
import org.bukkit.entity.Player;
import org.bukkit.map.MapCursor;
import org.bukkit.map.MapView;
import org.bukkit.plugin.java.JavaPlugin;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.stream.Collectors;

public final class MapWallTracker extends JavaPlugin implements TabExecutor {

    private static final List<String> SUBCOMMANDS =
            List.of("addwall", "add", "removewall", "remove", "list", "reload");

    /** Map IDs that should show player arrows. */
    private final Set<Integer> tracked = new TreeSet<>();
    /** The renderer we attached to each map, so it can be found and removed again. */
    private final Map<Integer, PlayerCursorRenderer> renderers = new HashMap<>();
    /** Map IDs we've already warned about, so the log isn't spammed. */
    private final Set<Integer> missingWarned = new HashSet<>();

    private volatile TrackerSettings settings;

    @Override
    public void onEnable() {
        saveDefaultConfig();
        loadFromConfig();
        var cmd = getCommand("walltracker");
        if (cmd != null) {
            cmd.setExecutor(this);
            cmd.setTabCompleter(this);
        }
        attachAll();
        // Re-check every 5 seconds in case a map was reloaded or another plugin
        // cleared the map's renderers.
        Bukkit.getScheduler().runTaskTimer(this, this::attachAll, 100L, 100L);
        getLogger().info("Tracking players on " + tracked.size() + " map(s).");
    }

    @Override
    public void onDisable() {
        for (Integer id : new ArrayList<>(renderers.keySet())) {
            detach(id);
        }
    }

    TrackerSettings settings() {
        return settings;
    }

    // ---------------------------------------------------------------- config

    private void loadFromConfig() {
        reloadConfig();
        FileConfiguration c = getConfig();
        tracked.clear();
        tracked.addAll(c.getIntegerList("tracked-maps"));
        settings = new TrackerSettings(
                c.getBoolean("show-names", true),
                c.getBoolean("show-spectators", false),
                c.getBoolean("hide-invisible", true),
                TrackerSettings.arrowFor(c.getString("self-colour"), MapCursor.Type.PLAYER),
                TrackerSettings.arrowFor(c.getString("others-colour"), MapCursor.Type.BLUE_MARKER));
    }

    private void saveTracked() {
        getConfig().set("tracked-maps", new ArrayList<>(tracked));
        saveConfig();
    }

    // ------------------------------------------------------------- renderers

    @SuppressWarnings("deprecation") // Bukkit.getMap(int) is the only way to look up a map by ID.
    private void attachAll() {
        for (Integer id : tracked) {
            MapView view = Bukkit.getMap(id);
            if (view == null) {
                if (missingWarned.add(id)) {
                    getLogger().warning("Map #" + id + " doesn't exist; skipping it.");
                }
                continue;
            }
            missingWarned.remove(id);
            PlayerCursorRenderer r = renderers.computeIfAbsent(id, k -> new PlayerCursorRenderer(this));
            if (!view.getRenderers().contains(r)) {
                view.addRenderer(r);
            }
        }
    }

    @SuppressWarnings("deprecation")
    private void detach(int id) {
        PlayerCursorRenderer r = renderers.remove(id);
        if (r == null) {
            return;
        }
        MapView view = Bukkit.getMap(id);
        if (view != null) {
            view.removeRenderer(r);
        }
    }

    // -------------------------------------------------------------- commands

    @Override
    public boolean onCommand(CommandSender sender, Command command, String label, String[] args) {
        if (args.length == 0) {
            help(sender, label);
            return true;
        }
        String sub = args[0].toLowerCase(Locale.ROOT);
        switch (sub) {
            case "list" -> {
                if (tracked.isEmpty()) {
                    info(sender, "No maps are tracked yet. Look at your map wall and run /" + label + " addwall.");
                } else {
                    info(sender, "Tracking " + tracked.size() + " map(s): "
                            + tracked.stream().map(i -> "#" + i).collect(Collectors.joining(", ")));
                }
            }
            case "reload" -> {
                Set<Integer> before = new HashSet<>(tracked);
                loadFromConfig();
                for (Integer id : before) {
                    if (!tracked.contains(id)) {
                        detach(id);
                    }
                }
                attachAll();
                ok(sender, "Reloaded. Tracking " + tracked.size() + " map(s).");
            }
            case "addwall", "removewall" -> {
                ItemFrame frame = targetFrame(sender);
                if (frame == null) {
                    return true;
                }
                Set<Integer> ids = WallScanner.scanWall(frame);
                if (ids.isEmpty()) {
                    error(sender, "No maps found on that wall.");
                    return true;
                }
                if (sub.equals("addwall")) {
                    int added = 0;
                    for (int id : ids) {
                        if (tracked.add(id)) {
                            added++;
                        }
                    }
                    saveTracked();
                    attachAll();
                    ok(sender, "Found " + ids.size() + " map(s) on the wall; " + added + " newly tracked.");
                } else {
                    int removed = 0;
                    for (int id : ids) {
                        if (tracked.remove(id)) {
                            detach(id);
                            removed++;
                        }
                    }
                    saveTracked();
                    ok(sender, "Stopped tracking " + removed + " map(s) on that wall.");
                }
            }
            case "add", "remove" -> {
                int id = targetMapId(sender);
                if (id < 0) {
                    return true;
                }
                if (sub.equals("add")) {
                    if (tracked.add(id)) {
                        saveTracked();
                        attachAll();
                        ok(sender, "Now tracking map #" + id + ".");
                    } else {
                        info(sender, "Map #" + id + " is already tracked.");
                    }
                } else {
                    if (tracked.remove(id)) {
                        detach(id);
                        saveTracked();
                        ok(sender, "Stopped tracking map #" + id + ".");
                    } else {
                        info(sender, "Map #" + id + " wasn't tracked.");
                    }
                }
            }
            default -> help(sender, label);
        }
        return true;
    }

    @Override
    public List<String> onTabComplete(CommandSender sender, Command command, String alias, String[] args) {
        if (args.length == 1) {
            String p = args[0].toLowerCase(Locale.ROOT);
            return SUBCOMMANDS.stream().filter(s -> s.startsWith(p)).toList();
        }
        return List.of();
    }

    /** The item frame the player is looking at, or null (with a message). */
    private ItemFrame targetFrame(CommandSender sender) {
        if (!(sender instanceof Player player)) {
            error(sender, "Run this in-game while looking at a map on the wall.");
            return null;
        }
        Entity e = player.getTargetEntity(10);
        if (e instanceof ItemFrame frame) {
            return frame;
        }
        error(sender, "Look at a map in an item frame (within 10 blocks) and try again.");
        return null;
    }

    /** The map ID the player is looking at in a frame, or holding; -1 (with a message) if none. */
    private int targetMapId(CommandSender sender) {
        if (!(sender instanceof Player player)) {
            error(sender, "Run this in-game while looking at or holding a map.");
            return -1;
        }
        Entity e = player.getTargetEntity(10);
        if (e instanceof ItemFrame frame) {
            int id = WallScanner.mapIdIn(frame);
            if (id >= 0) {
                return id;
            }
        }
        int held = WallScanner.mapIdOf(player.getInventory().getItemInMainHand());
        if (held >= 0) {
            return held;
        }
        error(sender, "Look at a framed map or hold a map, then try again.");
        return -1;
    }

    private void help(CommandSender s, String label) {
        info(s, "MapWallTracker commands:");
        info(s, "/" + label + " addwall - track every map on the wall you're looking at");
        info(s, "/" + label + " add - track the map you're looking at or holding");
        info(s, "/" + label + " removewall | remove - stop tracking");
        info(s, "/" + label + " list - show tracked map IDs");
        info(s, "/" + label + " reload - reload config.yml");
    }

    private static void ok(CommandSender s, String msg) {
        s.sendMessage(Component.text(msg, NamedTextColor.GREEN));
    }

    private static void info(CommandSender s, String msg) {
        s.sendMessage(Component.text(msg, NamedTextColor.GRAY));
    }

    private static void error(CommandSender s, String msg) {
        s.sendMessage(Component.text(msg, NamedTextColor.RED));
    }
}
