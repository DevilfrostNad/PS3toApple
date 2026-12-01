# Third-party components

The launcher, its tools and the Signal and sample generators are distributed under the [project MIT license](LICENSE). The release also includes third-party code. The complete upstream notices copied by the packager are under `Contents/Resources/Licenses` in the launcher and exported games.

- **ps3recomp** supplies the PPU/SPU translation tools and runtime. See the [pinned source and license](https://github.com/sp00nznet/ps3recomp/tree/e85647a33ce5f9391788f0e3f52ab395a7fe6a89) and the [integration patch](runtime.patch).
- **SDL2** provides game input support. [Pinned SDL source](https://github.com/libsdl-org/SDL/tree/5d249570393f7a37e037abf22cd6012a4cc56a71)
- **glslang** and **SPIRV-Cross** are used in shader translation. [Pinned glslang source](https://github.com/KhronosGroup/glslang/tree/c5cc7f5e8e10fb67e9ef973d08c22cdd70b3f005) · [Pinned SPIRV-Cross source](https://github.com/KhronosGroup/SPIRV-Cross/tree/8c854b7768200b55b4e78899c316cde37f598e96)
- **SMAA** antialiasing is included via ps3recomp. [Upstream notice](https://github.com/sp00nznet/ps3recomp/blob/e85647a33ce5f9391788f0e3f52ab395a7fe6a89/third_party/smaa/LICENSE.txt)
- **Basic Water** is a separate homebrew game by utkuhalis. The launcher fetches the author's binary on demand and verifies its checksum. The image of the flight screen in the documentation was captured during testing. The launcher's aviation artwork was generated for this project. [Basic Water 2.0.0](https://github.com/utkuhalis/ps3-homebrew/releases/tag/v2.0.0)

NX2Apple is credited as a design reference. [NX2Apple](https://github.com/LNPANDY/NX2Apple)

For encrypted disc executables the launcher downloads the unmodified official RPCS3 Apple silicon release into the user cache and invokes its headless decryption command. The download is verified by SHA-256 before extraction and execution. RPCS3 is distributed by its authors. [Official builds](https://github.com/RPCS3/rpcs3-binaries-mac-arm64/releases) · [RPCS3 source and licenses](https://github.com/RPCS3/rpcs3)
