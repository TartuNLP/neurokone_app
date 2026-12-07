package ee.ut.cs.nlp.neurokone;

import android.app.Application;
import android.content.Context;
import android.os.Build;

public class KoneSunteesiApp extends Application {

    private static Context storageContext;

    public void onCreate() {
        super.onCreate();
        // The engine now reads the models from the APK; drop the old copy.
        ModelAssets.deleteOldCopies(this);
        Context appContext = getApplicationContext();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            KoneSunteesiApp.storageContext = appContext.createDeviceProtectedStorageContext();
        }
        else {
            KoneSunteesiApp.storageContext = appContext;
        }
    }
}
