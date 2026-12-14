import 'package:logger/logger.dart';
import 'package:neurokone/synth/tts_failure.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

class TfModel {
  Logger logger = Logger();
  final String TAG;
  late String modulePath;
  late Interpreter mModule;

  /// Completes when the model is loaded; fails with [TtsFailure.modelLoad].
  late final Future<void> ready;

  TfModel(this.TAG) {
    modulePath = 'assets/$TAG.tflite';
    ready = loadModel();
    // Whoever awaits [ready] gets the failure; it isn't an unhandled error.
    ready.catchError((Object _) {});
  }

  Future<void> loadModel() async {
    try {
      mModule = await Interpreter.fromAsset(modulePath);
    } catch (e) {
      logger.w('Loading $modulePath failed: ${e.runtimeType}');
      throw const TtsException(TtsFailure.modelLoad);
    }
    logger.d('Loaded $modulePath');
  }

  //Performs inference on the model and returns model's output as Tensor.
  //Input should already formatted to to model's input shape.
  Tensor invokeModel(List<Object> inputList) {
    var inputTensors = mModule.getInputTensors();

    for (int i = 0; i < inputList.length; i++) {
      Tensor tensor = inputTensors.elementAt(i);
      final newShape = tensor.getInputShapeIfDifferent(inputList[i]);
      if (newShape != null) {
        mModule.resizeInputTensor(i, newShape);
      }
    }
    try {
      mModule.allocateTensors();
    } catch (_) {
      // The tensors for this input didn't fit in memory.
      throw const TtsException(TtsFailure.memory);
    }

    try {
      inputTensors = mModule.getInputTensors();
      for (int i = 0; i < inputList.length; i++) {
        inputTensors.elementAt(i).setTo(inputList[i]);
      }
      mModule.invoke();
    } catch (_) {
      throw const TtsException(TtsFailure.other, 'I');
    }

    return mModule.getOutputTensor(0);
  }
}
