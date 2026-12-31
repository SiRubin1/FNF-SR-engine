package;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import Song;

typedef SongStats =
{
	var ok:Bool;
	var bpm:Float;
	var total:Int;
	var peak:Int;
	var avg:Float;
	var lastMs:Float;
	var cols:Array<Int>;
}

class SongInfoPanel extends FlxGroup
{
	static inline var PANEL_W:Int = 640;
	static inline var PANEL_H:Int = 340;
	static inline var GRAPH_W:Int = 600;
	static inline var GRAPH_H:Int = 150;
	static inline var MAX_BARS:Int = 600;

	static var cache:Map<String, SongStats> = new Map<String, SongStats>();

	public var isOpen(default, null):Bool = false;

	var bars:Array<FlxSprite> = [];
	var title:FlxText;
	var info:FlxText;
	var graphLbl:FlxText;
	var startLbl:FlxText;
	var endLbl:FlxText;
	var graphX:Float;
	var graphBottom:Float;

	public function new()
	{
		super();
		cache.clear(); // charts may have been edited since the last visit

		var px:Float = (FlxG.width - PANEL_W) / 2;
		var py:Float = (FlxG.height - PANEL_H) / 2;
		graphX = px + 20;
		graphBottom = py + 282;

		var bg:FlxSprite = new FlxSprite(px, py).makeGraphic(PANEL_W, PANEL_H, FlxColor.BLACK);
		bg.alpha = 0.85;
		bg.scrollFactor.set();
		add(bg);

		title = makeText(px + 20, py + 14, PANEL_W - 40, 28, FlxTextAlign.LEFT);
		info = makeText(px + 20, py + 54, PANEL_W - 40, 20, FlxTextAlign.LEFT);
		graphLbl = makeText(px + 20, graphBottom - GRAPH_H - 24, PANEL_W - 40, 16, FlxTextAlign.LEFT);
		startLbl = makeText(px + 20, graphBottom + 4, 200, 16, FlxTextAlign.LEFT);
		endLbl = makeText(px + PANEL_W - 220, graphBottom + 4, 200, 16, FlxTextAlign.RIGHT);

		// enough bars for the highest quality setting, the unused ones stay hidden
		for (i in 0...MAX_BARS)
		{
			var bar:FlxSprite = new FlxSprite(graphX, graphBottom).makeGraphic(1, 1, FlxColor.WHITE);
			bar.scrollFactor.set();
			bar.visible = false;
			bars.push(bar);
			add(bar);
		}

		visible = false;
	}

	function makeText(x:Float, y:Float, w:Float, size:Int, align:FlxTextAlign):FlxText
	{
		var t:FlxText = new FlxText(x, y, w, '', size);
		t.setFormat(Paths.font("vcr.ttf"), size, FlxColor.WHITE, align, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		t.borderSize = 1.25;
		t.scrollFactor.set();
		add(t);
		return t;
	}

	public function hide():Void
	{
		isOpen = false;
		visible = false;
	}

	static function quality():Int
	{
		var q:Int = ClientPrefs.data.graphQuality;
		if (q < 50) q = 50;
		if (q > MAX_BARS) q = MAX_BARS;
		return q;
	}

	public function showSong(name:String, diff:String, folder:String, jsonName:String):Void
	{
		isOpen = true;
		visible = true;
		title.text = name + ' - ' + diff.toUpperCase();

		var count:Int = quality();
		var st:SongStats = getStats(folder, jsonName, count);
		for (bar in bars) bar.visible = false;

		if (!st.ok)
		{
			info.text = 'No chart data found';
			graphLbl.text = '';
			startLbl.text = '';
			endLbl.text = '';
			return;
		}

		info.text = 'BPM: ' + st.bpm + '    Notes: ' + st.total
			+ '\nPeak NPS: ' + st.peak + '    Avg NPS: ' + FlxMath.roundDecimal(st.avg, 1);
		graphLbl.text = 'Notes per second (peak ' + st.peak + ')';
		startLbl.text = '0:00';
		endLbl.text = 'Last note ' + clock(st.lastMs);

		for (i in 0...count)
		{
			var v:Int = st.cols[i];
			if (v <= 0) continue;

			// bar edges are rounded from the exact position, so the bars always fill the graph width
			var x0:Int = Math.floor(i * GRAPH_W / count);
			var x1:Int = Math.floor((i + 1) * GRAPH_W / count);
			var w:Int = x1 - x0;
			if (w > 2) w -= 1; // 1px gap between wide bars

			var h:Int = Std.int(Math.max(1, Math.round(v / st.peak * GRAPH_H)));
			var bar:FlxSprite = bars[i];
			bar.setGraphicSize(w, h);
			bar.updateHitbox();
			bar.setPosition(graphX + x0, graphBottom - h);
			bar.color = FlxColor.interpolate(0xFF3A8CFF, 0xFFFF3A3A, v / st.peak);
			bar.visible = true;
		}
	}

	static function clock(ms:Float):String
	{
		var s:Int = Std.int(ms / 1000);
		var sec:Int = s % 60;
		return Std.int(s / 60) + ':' + (sec < 10 ? '0' : '') + sec;
	}

	static function getStats(folder:String, jsonName:String, barCount:Int):SongStats
	{
		var key:String = folder + '|' + jsonName + '|' + barCount;
		#if MODS_ALLOWED
		key = Paths.currentModDirectory + '|' + key;
		#end

		var cached:SongStats = cache.get(key);
		if (cached != null) return cached;

		var stats:SongStats = {ok: false, bpm: 0, total: 0, peak: 0, avg: 0, lastMs: 0, cols: []};
		try
		{
			var song:SwagSong = Song.loadFromJson(jsonName, folder, true);
			stats.bpm = song.bpm;

			var times:Array<Float> = [];
			for (section in song.notes)
			{
				if (section.sectionNotes == null) continue;
				for (n in section.sectionNotes)
				{
					var note:Array<Dynamic> = n;
					if (note[1] < 0) continue; // old-format event
					times.push(note[0]);
				}
			}

			var total:Int = times.length;
			if (total > 0)
			{
				times.sort(function(a:Float, b:Float):Int return a < b ? -1 : (a > b ? 1 : 0));

				var lastMs:Float = times[total - 1];
				var colDur:Float = (lastMs + 1) / barCount;
				var cols:Array<Int> = [for (_ in 0...barCount) 0];
				var lo:Int = 0;
				var hi:Int = 0;
				var peak:Int = 0;

				// sliding 1 second window. Each column keeps the highest value seen inside it,
				// so the tallest bar is exactly the peak at any quality setting.
				for (c in 0...barCount)
				{
					var colEnd:Float = (c + 1) * colDur;
					var best:Int = 0;
					while (hi < total && times[hi] <= colEnd)
					{
						var t:Float = times[hi];
						hi++;
						while (times[lo] <= t - 1000) lo++;
						if (hi - lo > best) best = hi - lo;
					}
					while (lo < hi && times[lo] <= colEnd - 1000) lo++;
					if (hi - lo > best) best = hi - lo;

					cols[c] = best;
					if (best > peak) peak = best;
				}

				var span:Float = lastMs - times[0];
				stats.ok = true;
				stats.total = total;
				stats.peak = peak;
				stats.avg = span > 1000 ? total / (span / 1000) : total;
				stats.lastMs = lastMs;
				stats.cols = cols;
			}
		}
		catch (e:Dynamic) {}

		cache.set(key, stats);
		return stats;
	}
}