import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../theme/app_colors.dart';

class CustomerScanCamera extends StatefulWidget {
  const CustomerScanCamera({
    super.key,
    required this.onConfirm,
    required this.onCancel,
  });

  final ValueChanged<XFile> onConfirm;
  final VoidCallback onCancel;

  @override
  State<CustomerScanCamera> createState() => _CustomerScanCameraState();
}

class _CustomerScanCameraState extends State<CustomerScanCamera>
    with WidgetsBindingObserver {
  final _picker = ImagePicker();
  static const _maxBytes = 5 * 1024 * 1024;
  CameraController? _camera;
  Future<void> _cameraQueue = Future<void>.value();
  int _generation = 0;
  bool _foreground = true;
  bool _busy = false;
  bool _flash = false;
  double _minZoom = 1;
  double _maxZoom = 1;
  double _zoom = 1;
  double _baseZoom = 1;
  String? _error;
  ({XFile file, Uint8List bytes})? _photo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      if (!_busy && _photo == null && _camera == null) _scheduleCamera();
    } else if (_camera != null || !_busy) {
      _scheduleCamera(open: false);
    }
  }

  void _scheduleCamera({bool open = true}) {
    final generation = ++_generation;
    final previous = _camera;
    _camera = null;
    _flash = false;
    if (mounted) setState(() {});
    _cameraQueue = _cameraQueue.then((_) async {
      CameraController? pending;
      try {
        await previous?.dispose();
        if (!open || !_current(generation)) return;
        final cameras = await availableCameras();
        if (!_current(generation)) return;
        if (cameras.isEmpty) {
          setState(() => _error = 'No camera is available on this device.');
          return;
        }
        final rear = cameras.firstWhere(
          (camera) => camera.lensDirection == CameraLensDirection.back,
          orElse: () => cameras.first,
        );
        final controller = pending = CameraController(
          rear,
          ResolutionPreset.medium,
          enableAudio: false,
        );
        await controller.initialize();
        if (!_current(generation)) return;
        try {
          _minZoom = await controller.getMinZoomLevel();
          _maxZoom = await controller.getMaxZoomLevel();
        } on CameraException {
          _minZoom = _maxZoom = 1;
        }
        if (!_current(generation)) return;
        setState(() {
          _camera = controller;
          _zoom = _minZoom;
          _error = null;
        });
        pending = null;
      } catch (error) {
        if (!_current(generation)) return;
        final denied =
            error is CameraException && error.code.startsWith('CameraAccess');
        setState(() => _error = denied
            ? 'Allow camera access in device settings or choose a photo.'
            : 'Camera unavailable. Retry or choose a photo.');
      } finally {
        await pending?.dispose();
      }
    }).catchError((Object _) {
      if (_current(generation)) {
        setState(() => _error = 'Camera unavailable. Please retry.');
      }
    });
  }

  bool _current(int generation) =>
      mounted && _foreground && generation == _generation && _photo == null;

  Future<void> _select({required bool gallery}) async {
    if (_busy) return;
    final camera = _camera;
    if (!gallery && camera == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (gallery) {
        _scheduleCamera(open: false);
        await _cameraQueue;
      }
      if (!mounted) return;
      final file = gallery
          ? await _picker.pickImage(
              source: ImageSource.gallery,
              imageQuality: 85,
              maxWidth: 1600,
              maxHeight: 1600,
            )
          : await camera!.takePicture();
      if (!mounted || file == null) return;
      final size = await file.length();
      if (size == 0 || size > _maxBytes) {
        if (mounted) {
          setState(() => _error = 'Choose a valid image under 5 MB.');
        }
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() => _photo = (file: file, bytes: bytes));
      _scheduleCamera(open: false);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open the photo. Please try again.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_foreground &&
            _photo == null &&
            _camera == null &&
            _error == null) {
          _scheduleCamera();
        }
      }
    }
  }

  Future<void> _toggleFlash() async {
    final camera = _camera;
    if (camera == null || _busy) return;
    try {
      await camera.setFlashMode(_flash ? FlashMode.off : FlashMode.torch);
      if (mounted && identical(camera, _camera)) {
        setState(() => _flash = !_flash);
      }
    } catch (_) {
      if (mounted && identical(camera, _camera)) {
        setState(() => _error = 'Flash is unavailable on this camera.');
      }
    }
  }

  Future<void> _focus(Offset point) async {
    final camera = _camera;
    if (camera == null || _busy) return;
    try {
      await camera.setFocusPoint(point);
    } catch (_) {
      // Some cameras provide continuous autofocus only.
    }
  }

  Future<void> _setZoom(ScaleUpdateDetails details) async {
    final camera = _camera;
    if (camera == null ||
        _busy ||
        details.pointerCount < 2 ||
        _maxZoom <= _minZoom) {
      return;
    }
    final zoom = (_baseZoom * details.scale).clamp(_minZoom, _maxZoom);
    if ((zoom - _zoom).abs() < 0.05) return;
    _zoom = zoom;
    try {
      await camera.setZoomLevel(zoom);
    } catch (_) {
      // Zoom availability can change when the camera is suspended.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    final camera = _camera;
    _camera = null;
    _cameraQueue.then((_) => camera?.dispose()).catchError((Object _) {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final camera = _camera;
    final theme = Theme.of(context);
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: AspectRatio(
            aspectRatio: 4 / 5,
            child: ColoredBox(
              color: AppColors.darkSurface,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(
                    child: photo != null
                        ? Image.memory(photo.bytes, fit: BoxFit.contain)
                        : camera != null
                            ? _preview(camera)
                            : _error == null
                                ? const CircularProgressIndicator()
                                : const Icon(Icons.no_photography_outlined,
                                    color: Colors.white70, size: 48),
                  ),
                  if (camera != null && photo == null)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: IconButton.filledTonal(
                        tooltip: _flash ? 'Turn flash off' : 'Turn flash on',
                        onPressed: _busy ? null : _toggleFlash,
                        icon: Icon(_flash ? Icons.flash_on : Icons.flash_off),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (_busy) const LinearProgressIndicator(),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(
            _error ??
                (photo == null
                    ? 'Fit one product inside the frame with its label facing you.'
                    : 'Check that the label is sharp and readable.'),
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 8,
          children: [
            if (photo != null) ...[
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    _photo = null;
                    _error = null;
                  });
                  _scheduleCamera();
                },
                child: const Text('Retake'),
              ),
              FilledButton.icon(
                onPressed: () => widget.onConfirm(photo.file),
                icon: const Icon(Icons.auto_awesome_outlined),
                label: const Text('Identify product'),
              ),
            ] else ...[
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _select(gallery: true),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Gallery'),
              ),
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : camera != null
                        ? () => _select(gallery: false)
                        : _error != null
                            ? () {
                                setState(() => _error = null);
                                _scheduleCamera();
                              }
                            : null,
                icon: const Icon(Icons.camera_alt_outlined),
                label: Text(camera == null && _error != null
                    ? 'Retry camera'
                    : 'Capture'),
              ),
            ],
          ],
        ),
        TextButton(
            onPressed: _busy ? null : widget.onCancel,
            child: const Text('Close camera')),
      ],
    );
  }

  Widget _preview(CameraController camera) => CameraPreview(
        camera,
        child: LayoutBuilder(
          builder: (context, constraints) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (event) => _focus(Offset(
              event.localPosition.dx / constraints.maxWidth,
              event.localPosition.dy / constraints.maxHeight,
            )),
            onScaleStart: (_) => _baseZoom = _zoom,
            onScaleUpdate: _setZoom,
            child: Center(
              child: FractionallySizedBox(
                widthFactor: 0.75,
                heightFactor: 0.65,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: AppColors.primaryGreen, width: 3),
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
