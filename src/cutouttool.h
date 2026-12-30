// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

// `kuva --cut-out …`: finds the subject of a picture and makes the rest transparent. Runs as
// a process of its own, started by Cutout: the model needs a few gigabytes for a moment, and
// this way every byte goes back when it is done, and it can be stopped at any time.
//
//   kuva --cut-out check                      is ONNX Runtime there?
//   kuva --cut-out MODEL PICTURE OUT.png
//
// ONNX Runtime is loaded when needed (see third_party/onnxruntime), so Kuva neither needs it
// to build nor to run.
namespace CutoutTool {
enum Exit { Done = 0, Failed = 1, NoEngine = 3, NoSubject = 4 };
// True when the command line asks for this; `code` is then what main() should return.
bool run(int argc, char **argv, int *code);
}
