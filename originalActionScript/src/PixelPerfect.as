package
{
   import com.adobe.pixelperfect.Ruler;
   import flash.desktop.NativeApplication;
   import flash.display.Sprite;
   
   [SWF(width="500", height="375", backgroundColor="#869ca7", frameRate="24")]
   public class PixelPerfect extends Sprite
   {
      
      public function PixelPerfect()
      {
         super();
         NativeApplication.nativeApplication.autoExit = true;
         new Ruler();
         stage.nativeWindow.close();
      }
   }
}

