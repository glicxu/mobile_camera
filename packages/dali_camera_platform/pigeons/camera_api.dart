import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'dali_camera_platform',
    dartOut: 'lib/src/camera_api.g.dart',
    kotlinOut:
        'android/src/main/kotlin/com/dalicamera/dali_camera_platform/CameraApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.dalicamera.dali_camera_platform',
    ),
    swiftOut:
        'ios/dali_camera_platform/Sources/dali_camera_platform/CameraApi.g.swift',
  ),
)
class CameraSnapshot {
  CameraSnapshot({
    required this.ready,
    required this.front,
    required this.configurationId,
    required this.aspectRatio,
    required this.minimumEV,
    required this.maximumEV,
    required this.currentEV,
    required this.supportsLock,
    required this.locked,
    this.minimumZoom,
    this.maximumZoom,
    this.currentZoom,
    this.supportsTap,
    this.minimumISO,
    this.maximumISO,
    this.minimumShutter,
    this.maximumShutter,
    this.currentISO,
    this.currentShutter,
    this.manualExposure,
    this.currentAperture,
    this.exposureOffset,
    this.cameraName,
    this.lensName,
  });
  bool ready;
  bool front;
  String configurationId;
  double aspectRatio;
  double minimumEV;
  double maximumEV;
  double currentEV;
  bool supportsLock;
  bool locked;
  double? minimumZoom;
  double? maximumZoom;
  double? currentZoom;
  bool? supportsTap;
  double? minimumISO;
  double? maximumISO;
  double? minimumShutter;
  double? maximumShutter;
  double? currentISO;
  double? currentShutter;
  bool? manualExposure;
  double? currentAperture;
  double? exposureOffset;
  String? cameraName;
  String? lensName;
}

class PhotoHandle {
  PhotoHandle({
    required this.path,
    required this.id,
    required this.unsaved,
    this.mimeType,
  });
  String path;
  String id;
  bool unsaved;
  String? mimeType;
}

class PhotoImport {
  PhotoImport({required this.photos, required this.skipped});
  List<PhotoHandle> photos;
  int skipped;
}

class LibraryPhoto {
  LibraryPhoto({required this.id, required this.title});
  String id;
  String title;
}

class PhotoLibrary {
  PhotoLibrary({required this.photos, required this.status});
  List<LibraryPhoto> photos;
  String status;
}

class ShootingModeRequest {
  ShootingModeRequest({
    required this.configurationId,
    required this.requestId,
    required this.focusStrategy,
    required this.capturePriority,
    this.focusX,
    this.focusY,
  });
  String configurationId;
  String requestId;
  String focusStrategy;
  String capturePriority;
  double? focusX;
  double? focusY;
}

class ShootingModeResult {
  ShootingModeResult({
    required this.configurationId,
    required this.requestId,
    required this.requestedFocusStrategy,
    required this.appliedFocusStrategy,
    required this.requestedCapturePriority,
    required this.appliedCapturePriority,
    this.fallbackReason,
  });
  String configurationId;
  String requestId;
  String requestedFocusStrategy;
  String appliedFocusStrategy;
  String requestedCapturePriority;
  String appliedCapturePriority;
  String? fallbackReason;
}

@HostApi()
abstract class CameraHostApi {
  @async
  CameraSnapshot start(bool front);
  void stop();
  String configurePhotoLocation(bool enabled, bool requestPermission);
  @async
  PhotoHandle capture(bool shutterSound, String? debugMetadata);
  @async
  String photoMetadata(String identifier, bool libraryAsset);
  @async
  PhotoHandle editPhotoMetadata(PhotoHandle original, String metadata);
  PhotoHandle? recover();
  @async
  void save(PhotoHandle photo);
  String? replacementTarget(PhotoHandle original);
  @async
  void replacePhoto(String id, PhotoHandle edited);
  @async
  void saveCaptured(PhotoHandle original, PhotoHandle processed);
  void discard(PhotoHandle photo);
  @async
  void share(PhotoHandle photo);
  @async
  PhotoHandle? pickPhoto();
  @async
  PhotoImport pickPhotos(bool folder);
  @async
  String analyzePhoto(PhotoHandle photo);
  @async
  PhotoLibrary listPhotoLibrary();
  @async
  PhotoLibrary listPhotoPage(int offset, int limit);
  @async
  PhotoHandle loadPhotoPreview(String id, int maximumSize);
  @async
  String photoInfo(String id);
  @async
  void setPhotoFavorite(String id, bool favorite);
  @async
  void deleteLibraryPhoto(String id);
  @async
  PhotoHandle loadLibraryPhoto(String id);
  @async
  PhotoHandle renderEffects(PhotoHandle original, String recipe);
  @async
  PhotoHandle render(
    PhotoHandle original,
    double rotationDegrees,
    bool crop,
    double strength,
  );
  @async
  CameraSnapshot setControls(String configurationId, double ev, bool locked);
  @async
  PhotoHandle renderStyle(
    PhotoHandle original,
    List<double> matrix,
    double softness,
    double detail,
    String? watermarkPath,
  );
  @async
  PhotoHandle renderFilter(
    PhotoHandle original,
    List<double> matrix,
    List<double> parameters,
    String? watermarkPath,
  );
  void setVoicePhrase(String phrase);
  void releasePhoto(PhotoHandle photo);
  @async
  void reconcilePrivatePhotos(List<String> retainedPaths);
  @async
  CameraSnapshot setZoom(String configurationId, double zoom);
  @async
  CameraSnapshot meter(
    String configurationId,
    double x,
    double y,
    bool focusOnly,
  );
  @async
  CameraSnapshot setManualExposure(
    String configurationId,
    double? seconds,
    double? iso,
    bool resetFocus,
  );
  @async
  ShootingModeResult applyShootingMode(ShootingModeRequest request);
  void openSettings();
  @async
  bool setVoiceEnabled(bool enabled);
  void setDepthPreview(String configurationId, int level, String? subjectRect);
}

@FlutterApi()
abstract class CameraEvents {
  void analysis(String json);
  void state(CameraSnapshot snapshot);
  void error(String code, String message);
  void voiceShutter();
  void voiceState(bool listening, String status);
}
