#pragma once

#include <cstdint>
#include <string_view>
#if defined(_WIN32) && !defined(INTELENGINE_NO_LOADER)
#include <windows.h>
#endif

// IntelEngine's interface, for other SKSE plugins (version 1, IntelEngine 4.3).
//
// A small C interface: ask IntelEngine what somebody is doing, whether anyone
// is on the way to the player, and hand it a wish of your own. Exported as
// IntelEngine_RequestApi(version) in IntelEngine.dll and found at runtime with
// GetModuleHandle/GetProcAddress (RequestApi1 below does it), at SKSE's
// kPostLoad or later. The table stays good for the whole session. Null means
// IntelEngine is not installed, or is older than 4.3: carry on without it.
//
// WHAT IT CHANGES. Query only reads. Submit hands in a wish, and "accepted"
// means it was taken in, not that it will happen: IntelEngine's own pace, the
// game and the player still decide. No bond, romance, marriage, parentage or
// score is changed by either.
//
// VERSIONING. A version is never changed in place: a new function comes in a
// new table with a higher number. The JSON only grows: ignore fields, words
// and numbers you do not know. An unknown version returns null.
//
// THREADS. Call both functions on the game's thread, in a running game: from
// an SKSE task, a game event sink, or a Papyrus native registered without the
// NoWait flag. From any other thread queue an SKSE task first. Neither calls
// back into your plugin.
//
// TIMING. The events (docs/EVENTS.md) are sent from an SKSE task of their own,
// after what they tell has been noted: a read made when one arrives shows the
// state after it. Loading a save repeats nothing the save already held. A
// visitor who was still on the way in the save is called off, and "released"
// says so.
//
// FORM IDS are unsigned reference form ids, the player's is 20 (0x14). Look a
// reference up again after a load.

namespace IntelEngine_API {
    using Id = std::uint32_t;

    // What Query answers, as a JSON object unless it says array.
    enum Read : Id {
        // actor: anybody. Whether they are free:
        //
        //     { "status": "to_player", "toPlayer": true, "by": "IntelEngine",
        //       "kind": "seek_player", "active": true, "waiting": false,
        //       "escorting": false, "task": "story", "state": 1,
        //       "scheduled": false }
        //
        // status, the one word to go by:
        //   free       nothing of ours, and nobody has announced them
        //   task       on an errand
        //   escorting  leading or bringing somebody
        //   waiting    waiting for somebody at a place
        //   to_player  on the way to the player, or about to set out; by says
        //              whose visit it is (IntelEngine, or the source of
        //              another mod's claim) and kind what for
        // scheduled: a meeting that was asked for through this interface lies
        // ahead (true with any status, "free" too). task, state: IntelEngine's
        // own names, for a log. 0 for a reference that is not there.
        Task = 1,

        // actor and other: how two people stand. With the player (20): only
        // what IntelEngine read itself; 0 for everybody Relationships holds,
        // because their bond is Relationships' to tell. Two others: what has
        // passed between them; 0 when nothing is known.
        Bond = 2,

        // actor and other 0: is somebody on the way to the player?
        //
        //     { "busy": true, "phase": "departed", "actor": 4660,
        //       "source": "IntelEngine", "id": "visit-4",
        //       "kind": "seek_player", "until": 41.7 }
        //
        // busy is all you need before you send somebody. phase: none; reserved
        // (about to set out); departed; claimed (another mod's); quiet (one
        // has just been there: hold off until `until`, in game days).
        Approach = 3,

        // actor: an array, the news handed in with "fact" that this person may
        // know.
        Facts = 4,

        // actor: an array, what was handed in for this person and where it
        // stands.
        Request = 5,

        // Since 4.4 (an older IntelEngine answers 0). actor: anybody or
        // anything that stands somewhere, or a location. other: how many at
        // most, 0 for eight, never more than 16. What goes round there, the
        // most telling first:
        //
        //     [ { "id": 41, "text": "...", "kind": "life", "town": true,
        //         "small": true, "days": 1.2, "about": [4660] } ]
        //
        // kind: deed (the player's), trouble, life (what people did), news.
        // town: of that town alone, else of the hold. small: nothing hangs on
        // it. What people keep out of sight of the guards is not among them.
        Talk = 6,

        // Optional 4.4 queries within the v1 table. Zero from an older DLL.
        // Reports: actor, maximum (1..16, default 8). Public reports available
        // to that speaker, not a claim that they have spoken of them.
        // Report: report number, actor. Published: PublicationKey, actor.
        // Both return one such report or nothing. No bypass for the author.
        // Companies: actor, 0. Public circles and local place, where known.
        Reports = 16, Report = 17, Published = 18, Companies = 19,

        // Public metadata only. First: zero-based offset. Second: maximum
        // (1..16, default 8). Empty array at end. No members or tip contents.
        NewsRoutes = 20, NewsBooks = 21, NewsGroups = 22,
        // PublicationKey(source,id), PublicationCheck(source,id). Current
        // number and previous number of a public notice or no response.
        // Does not reveal text, actors, witnesses, or who knows anything.
        PublicationState = 23
    };

    // Public lookup index for Submit's case-insensitive (source,id) pair.
    // NOT a credential. The full pair, not this hash, authorizes mutations.
    constexpr Id PublicationKey(std::string_view publisher,std::string_view name) {
        auto mix=[](Id a,Id b) {
            Id h=a*0x9E3779B1u ^ (b+0x7F4A7C15u+(a<<6)+(a>>2));
            h^=h>>15;
            h*=0x2C1B3C6Du;
            return h^(h>>12);
        };
        auto part=[&](std::string_view s,Id n) {
            if (s.empty() || s.size()>48) return Id{};
            Id h=2166136261u;
            for (unsigned char c:s) {
                if (c>='A' && c<='Z') c+=32;
                if (!(c>='a' && c<='z') && !(c>='0' && c<='9') && c!='_' && c!='.' && c!='-') return Id{};
                h=(h^c)*16777619u;
            }
            const auto key=mix(h,n);
            return key?key:1u;
        };
        const auto a=part(publisher,1), b=part(name,2);
        return a && b ? mix(a,b)|0x80000000u : 0;
    }

    // Secondary index to check the exact pair on new records. As with
    // PublicationKey, this is for cooperating clients, never authentication.
    constexpr Id PublicationCheck(std::string_view publisher,std::string_view name) {
        return PublicationKey(name,publisher);
    }

    // What Submit answers.
    enum Result : Id {
        Invalid = 0,      // not understood
        Accepted = 1,
        Busy = 2,         // taken, later: the person, the way to the player, or
                          // that birthday or anniversary (one visit a date)
        Unavailable = 3,  // no game is running
        Forbidden = 4     // not this person: a child, somebody dead, or left alone by stories
    };

    struct Api1 {
        Id version;  // 1

        // Writes the answer (UTF-8, ending in NUL) into out and returns the
        // bytes it needs, the NUL included. Call with out null and capacity 0
        // to learn the size first. A buffer that is too small is left as it
        // is. 0: unknown, or no game is running.
        Id (*Query)(Id what, Id actor, Id other, char* out, Id capacity) noexcept;

        // One JSON object, UTF-8, at most 4096 bytes; length without the NUL.
        // Always: "v": 1, "op", "source" (your mod, always the same word),
        // "id" (your own, a new one each time; both 1 to 48 of A-Z a-z 0-9
        // _ . -) and "actor". The same source, id and actor name it again
        // later. op:
        //
        //   claim    you are about to send this person to the player: nobody
        //            of IntelEngine's sets out until you say
        //   arrived  ... they are there (IntelEngine holds off one game hour)
        //   release  ... they are not coming after all. A claim ends by itself
        //            after "days", one game day at most
        //   story    you would like this person to come and talk with the
        //            player: "reason" (birth, birthday, anniversary, relative,
        //            family, milestone, bond, commitment, reconciliation,
        //            question, promise, missed, news, visit), and if you like
        //            "fact" (at most 192 bytes: only what this person knows
        //            and may tell the player), "priority" 0 to 2, "days"
        //   moment   the same as a hint only: nobody is asked for
        //   cancel   takes back a story, moment or fact
        //   meeting  a meeting agreed with the player: "destination", "time"
        //   fact     news for a list of people ("audience", "scope", "fact")
        //
        // Since 4.4 (an older one answers Invalid), with a place and no actor:
        //
        //   rumor       something goes round a town: "place" (the form id of a
        //               location, or of anything that stands there), "text",
        //               and if you like "about", "circle", "stakes", "days"
        //               (docs/MOD_AUTHOR_API.md, "Adding a rumor"). The same
        //               source and id again replace what was said before
        //   rumor_correct  as rumor, requires "expected" (current number)
        //   rumor_over  takes it back, optional "expected" protects newer reports
        //   IntelEngine_RumorChanged: JSON with phase, current, previous
        //   (numbers only, no text). Query again for a particular listener.
        //
        // Returns a Result.
        Id (*Submit)(const char* bytes, Id length) noexcept;
    };

    using RequestFn = const void* (*)(Id);

#if defined(_WIN32) && !defined(INTELENGINE_NO_LOADER)
    inline const Api1* RequestApi1() noexcept {
        const auto dll = GetModuleHandleW(L"IntelEngine.dll");
        if (!dll) return nullptr;
        const auto fn = reinterpret_cast<RequestFn>(GetProcAddress(dll, "IntelEngine_RequestApi"));
        const auto* api = fn ? static_cast<const Api1*>(fn(1)) : nullptr;
        return api && api->version == 1 && api->Query && api->Submit ? api : nullptr;
    }
#endif
}
