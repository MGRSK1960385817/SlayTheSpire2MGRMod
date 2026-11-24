using Godot;
using MegaCrit.Sts2.Core.Entities.Creatures;
using MegaCrit.Sts2.Core.Entities.Players;
using MegaCrit.Sts2.Core.Helpers;
using MegaCrit.Sts2.Core.Nodes;
using MegaCrit.Sts2.Core.Nodes.Rooms;
using MegaCrit.Sts2.Core.Saves;
using MegaCrit.Sts2.Core.Settings;
using MegaCrit.Sts2.Core.TestSupport;
using Tuning = MGRMod.Mechanics.MgrVisualTuning.AttackNoteVfx;

namespace MGRMod.Mechanics;

internal sealed partial class MgrAttackNoteVfx : Node2D
{
    private readonly TaskCompletionSource _arrival = new();
    private readonly Vector2[] _shard = new Vector2[3];
    private Vector2 _source;
    private Vector2 _arcOffset;
    private float _arcPeak;
    private float _sizeScale;
    private float _impactScale;
    private float _flightSeconds;
    private float _impactSeconds;
    private float _age;
    private int _sparkCount;
    private bool _hasReachedImpact;

    public static Task PlayToImpact(Player player, Creature target, int forte, bool fast)
    {
        if (TestMode.IsOn || NonInteractiveMode.IsActive ||
            (NGame.Instance is not null && SaveManager.Instance.PrefsSave.FastMode == FastModeType.Instant) ||
            NCombatRoom.Instance is not { } room ||
            room.GetCreatureNode(target) is not { } targetNode ||
            room.CombatVfxContainer is not { } container ||
            !container.IsInsideTree())
        {
            return Task.CompletedTask;
        }

        Transform2D toLocal = container.GetGlobalTransformWithCanvas().AffineInverse();
        Vector2 impact = toLocal * (targetNode.GetCanvasTransform() * targetNode.VfxSpawnPosition);
        Vector2 source = new(-72f, 6f);
        if (room.GetCreatureNode(player.Creature) is { } sourceNode)
        {
            Vector2 sourceInViewport = sourceNode.GetCanvasTransform() * sourceNode.VfxSpawnPosition;
            Vector2 offset = toLocal * (sourceInViewport + Vector2.Up * Tuning.SourceRise) - impact;
            if (offset.LengthSquared() >= 12f * 12f)
                source = offset;
        }

        float timeScale = MgrVisualTiming.GetAnimationDurationScale(player);
        Vector2 normal = new Vector2(-source.Y, source.X).Normalized();
        float arcHeight = Mathf.Lerp(Tuning.MinimumArcHeight, Tuning.MaximumArcHeight,
            Random.Shared.NextSingle());
        arcHeight = Mathf.Min(arcHeight, source.Length() * 0.43f);
        float side = Random.Shared.Next(2) == 0 ? -1f : 1f;
        float positiveForte = Math.Max(0, forte);
        float forteGrowth = Tuning.MaximumForteSizeGrowth *
            (positiveForte / (positiveForte + Tuning.ForteHalfGrowth));
        float sizeScale = Tuning.BaseSize * (1f + forteGrowth);
        var vfx = new MgrAttackNoteVfx
        {
            Position = impact,
            _source = source,
            _arcOffset = normal * (arcHeight * side),
            _arcPeak = Mathf.Lerp(0.30f, 0.67f, Random.Shared.NextSingle()),
            _flightSeconds = Mathf.Max(fast ? Tuning.MinimumFastFlightSeconds : Tuning.MinimumFlightSeconds,
                (fast ? Tuning.FastFlightSeconds : Tuning.FlightSeconds) * timeScale),
            _impactSeconds = Mathf.Max(Tuning.MinimumImpactSeconds,
                (fast ? Tuning.FastImpactSeconds : Tuning.ImpactSeconds) * timeScale),
            _sizeScale = sizeScale,
            _impactScale = sizeScale * (fast ? 0.82f : 1f),
            _sparkCount = fast ? 3 : 5
        };
        container.AddChildSafely(vfx);
        return vfx._arrival.Task;
    }

    public override void _Process(double delta)
    {
        _age += (float)delta;
        if (!_hasReachedImpact && _age >= _flightSeconds)
        {
            _hasReachedImpact = true;
            _age = 0f;
            QueueRedraw();
            ReleaseArrivalAfterRedraw();
            return;
        }

        if (_hasReachedImpact && _age >= _impactSeconds)
        {
            QueueFree();
            return;
        }

        QueueRedraw();
    }

    public override void _ExitTree() => ReleaseArrivalAfterRedraw();

    public override void _Draw()
    {
        if (!_hasReachedImpact)
        {
            DrawTrail(_age / _flightSeconds, 1f);
            return;
        }

        float progress = Mathf.Clamp(_age / _impactSeconds, 0f, 1f);
        DrawImpact(progress);
    }

    private void ReleaseArrivalAfterRedraw()
    {
        if (_arrival.Task.IsCompleted)
            return;

        // QueueRedraw already enqueued the contact frame. Resume damage after
        // its draw update, or release it on teardown if the scene disappeared.
        TaskCompletionSource arrival = _arrival;
        Callable.From(() => { arrival.TrySetResult(); }).CallDeferred();
    }

    private void DrawTrail(float progress, float opacity)
    {
        const int segmentCount = 10;
        float tail = Mathf.Max(0f, progress - 0.28f);
        Vector2 previous = SamplePath(tail);
        if (progress > 0f)
        {
            for (int segment = 1; segment <= segmentCount; segment++)
            {
                float weight = segment / (float)segmentCount;
                Vector2 next = SamplePath(Mathf.Lerp(tail, progress, weight));
                DrawLine(previous, next, Tuning.GlowColor with { A = 0.25f * weight * opacity },
                    (2f + 6f * weight) * _sizeScale, true);
                DrawLine(previous, next, Tuning.EdgeColor with { A = 0.85f * weight * opacity },
                    (0.7f + 1.5f * weight) * _sizeScale, true);
                previous = next;
            }
        }

        Vector2 tangent = (SamplePath(Mathf.Min(1f, progress + 0.015f)) -
            SamplePath(Mathf.Max(0f, progress - 0.015f))).Normalized();
        DrawShard(previous - tangent * (29f * _sizeScale), previous, 4f * _sizeScale,
            Tuning.EdgeColor with { A = 0.48f * opacity });
        DrawShard(previous - tangent * (21f * _sizeScale), previous, 2.1f * _sizeScale,
            Tuning.CoreColor with { A = opacity });
    }

    private Vector2 SamplePath(float progress)
    {
        // The lateral offset begins and ends at zero. The crest moves along
        // the shot as well as across it, while the impact point stays fixed.
        float ascent = progress < _arcPeak
            ? progress / _arcPeak
            : (1f - progress) / (1f - _arcPeak);
        return _source.Lerp(Vector2.Zero, progress) +
            _arcOffset * Mathf.Sin(ascent * Mathf.Pi * 0.5f);
    }

    private void DrawImpact(float progress)
    {
        float fade = 1f - progress;
        float spread = 1f - fade * fade;
        float radius = Mathf.Lerp(9f, 40f, spread) * _impactScale;
        float angle = _arcOffset.Angle();
        DrawArc(Vector2.Zero, radius, angle, angle + 1.55f, 14,
            Tuning.EdgeColor with { A = 0.70f * fade }, 1.6f * _impactScale, true);
        DrawArc(Vector2.Zero, radius * 0.85f, angle + Mathf.Pi, angle + 4.37f, 12,
            Tuning.GlowColor with { A = 0.46f * fade }, 1.2f * _impactScale, true);

        for (int index = 0; index < _sparkCount; index++)
        {
            Vector2 direction = Vector2.FromAngle(angle + 0.24f + index * Mathf.Tau / _sparkCount);
            float distance = radius * (0.45f + (index % 3) * 0.19f);
            float length = Mathf.Lerp(19f, 5f, progress) * _impactScale;
            Color color = index % 2 == 0 ? Tuning.CoreColor : Tuning.EdgeColor;
            DrawShard(direction * distance, direction * (distance + length),
                1.8f * fade * _impactScale, color with { A = fade });
        }
    }

    private void DrawShard(Vector2 rear, Vector2 tip, float halfWidth, Color color)
    {
        if (halfWidth <= 0.03f)
            return;

        Vector2 direction = (tip - rear).Normalized();
        Vector2 edge = new Vector2(-direction.Y, direction.X) * halfWidth;
        _shard[0] = rear - edge;
        _shard[1] = rear + edge;
        _shard[2] = tip;
        DrawColoredPolygon(_shard, color);
    }
}
