# Rule cards

Composition knowledge is stored as rule cards, one JSON file per scene in `ComposeCoach/RuleCards/`
(bundled with the app). At shooting time the app picks the cards for the detected scene and the
problems the on-device checks found, and passes them to the cloud model as reference.

## File

```json
{
  "schemaVersion": 1,
  "scene": "portrait",
  "language": "zh-Hans",
  "sources": { "s_key": "url" },
  "cards": [ ... ]
}
```

## Card

| Field | Meaning |
| --- | --- |
| `id` | `<scene>.<group>.<name>`, stable; the log and evaluation key on it |
| `category` | Group for review: 裁切, 留白, 机位, 背景, 光线, 姿态, 合影, 自拍 … |
| `scenes` | Scenes the card applies to: portrait, people_scenery, landscape, architecture, food, pet, selfie |
| `title` | One-line rule |
| `trigger.when` | The situation that should trigger it, in words |
| `trigger.detect` | `device`: the on-device checks can detect it every frame; `device+llm`: the phone gives a signal, the cloud model confirms; `llm`: only the cloud model can judge it from the picture |
| `trigger.deviceRule` | Stage-1 rule ids that already detect it (comma-separated), if any |
| `action.type` | See below |
| `action.params` | Optional, e.g. `{"zoom": [2]}` |
| `action.text` | What to tell the person, concretely |
| `why` | One sentence, shown on request |
| `priority` | 5 = clear mistake to fix first … 2 = optional creative idea |
| `simulable` | The fix is a crop or zoom, so the scoring model can check it on the current frame |
| `examples` | Text description of a good and a bad case; `images` to be filled later |
| `sources` | Keys into the file's `sources` |
| `suppresses` | Exception cards only: card ids (or stage-1 rule ids such as `horizon`) to drop when this card applies, e.g. symmetric background → no "move off centre" advice |

## Action types

| Type | Who moves | Meaning |
| --- | --- | --- |
| `aimUp`, `aimDown` | photographer | tilt the camera up/down |
| `panLeft`, `panRight` | photographer | turn or shift the camera left/right (`a|b` = either, depending on the side) |
| `level` | photographer | rotate or straighten the phone |
| `stepBack`, `stepForward` | photographer | change distance |
| `moveSideways` | photographer | take a step left/right to change what is behind the subject |
| `lowerCamera`, `raiseCamera` | photographer | change camera height |
| `zoom` | photographer | switch to one of 0.5× / 1× / 2× (`params.zoom`) |
| `switchOrientation` | photographer | portrait ↔ landscape |
| `meter` | photographer | tap to meter on a point |
| `subjectMove`, `subjectTurn`, `subjectPose` | subject | where to stand, which way to face, how to pose |
| `arrange` | photographer | move objects in the scene: tidy the table, move a plate, take props away (food, still life, interiors) |
| `retake` | photographer | take another shot (burst, wipe the lens, steady the phone) |
| `none` | — | exception card, or advice with no camera move (wipe the lens, lure the pet with a treat) |

## Scenes and files

| Scene | File | Cards |
| --- | --- | --- |
| 人像（单人、合影、自拍） | `portrait.json` | 89 |
| 人物+风景 | `people_scenery.json` | 33 |
| 风景 | `landscape.json` | 36 |
| 建筑 / 街拍（含室内） | `architecture.json` | 33 |
| 美食 / 静物 | `food.json` | 31 |
| 宠物 | `pet.json` | 26 |

The app never suggests waiting (for light, for a passer-by), so timing advice is left out of the cards.

## On-device rules (`trigger.deviceRule`)

| Rule | Signal |
| --- | --- |
| `horizon` | gravity: phone rolled 1.5°–15° from level |
| `faceEdgeLeft`, `faceEdgeRight`, `headCut`, `headroom` | face box from Vision |
| `ankleEdge`, `kneeEdge`, `feetCut`, `handEdgeLeft`, `handEdgeRight` | body pose joints from Vision |
| `backlit`, `splitLight`, `overexposed`, `underexposed` | brightness of the frame and of each half of the face |
| `verticalsConverge` | architecture: camera pitched up 6°–30° (gravity) |
| `almostTopDown` | food: camera pitched down 58°–82°, between a flat lay and 45° |
| `petLookDown`, `petEdge`, `petSmall` | pet: cat/dog box from Vision, camera pitched down more than 35° |
| `ultrawideEdge`, `ultrawideClose`, `ultrawideFood` | current zoom is 0.5× plus face position/size or the food scene |
| `fullBodyLookDown` | feet visible and camera pitched down more than 12° |
