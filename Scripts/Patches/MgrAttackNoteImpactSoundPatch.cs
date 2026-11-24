using MegaCrit.Sts2.Core.Nodes.Audio;
using MGRMod.Characters;
using STS2RitsuLib.Patching.Models;

namespace MGRMod.Patches;

public sealed class MgrAttackNoteImpactSoundPatch : IPatchMethod
{
    public static string PatchId => "mgr_attack_note_impact_sound";
    public static string Description =>
        "Reduces native impact volume during Attack Note damage";

    public static ModPatchTarget[] GetTargets() =>
    [
        new(typeof(NAudioManager), nameof(NAudioManager.PlayOneShot),
            [typeof(string), typeof(Dictionary<string, float>), typeof(float)])
    ];

    public static void Prefix(string path, ref float volume)
    {
        if (MgrAudio.IsAttackNoteImpactSound(path))
            volume *= MgrAudio.AttackNoteImpactVolume;
    }
}
